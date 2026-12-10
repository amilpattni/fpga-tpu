"""Stop-and-wait UART client for the DE10-Lite inference board image."""
import binascii
import struct
from time import monotonic

import serial
import torch

STATUS={1:'unsupported protocol version',2:'image CRC mismatch',
        3:'UART framing error',4:'incomplete image / receive timeout',
        5:'inference core error or watchdog timeout'}


def request_packet(pixels: bytes, request_id: int) -> bytes:
    if len(pixels)!=784 or not 0<=request_id<=255:
        raise ValueError('Expected 784 pixel bytes and an 8-bit request ID.')
    payload=bytes([1,request_id])+pixels
    return b'IM'+payload+binascii.crc_hqx(payload,0xFFFF).to_bytes(2,'big')


def decode_response(packet: bytes, request_id: int) -> tuple[torch.Tensor,int]:
    if len(packet)!=48 or packet[:2]!=b'RS':
        raise RuntimeError('Unexpected FPGA response. Load hardware/build/quartus/full_system/full_system.sof.')
    if binascii.crc_hqx(packet[2:46],0xFFFF)!=int.from_bytes(packet[46:],'big'):
        raise RuntimeError('FPGA response CRC mismatch.')
    if packet[2]!=1 or packet[3]!=request_id:
        raise RuntimeError('FPGA response version/request ID mismatch.')
    if packet[4]:
        raise RuntimeError('FPGA rejected request: '+STATUS.get(packet[4],f'unknown status {packet[4]}'))
    scores=torch.tensor(struct.unpack('<10i',packet[6:46]),dtype=torch.int32)
    digit=packet[5]
    if digit!=scores.argmax().item():
        raise RuntimeError('FPGA predicted digit does not match its ten returned scores.')
    return scores,digit


class FpgaPredictor:
    """Load pixels and receive exact integer scores; only one request at a time."""
    def __init__(self,port: str,baud: int=115200,timeout: float=2.0):
        self.timeout=timeout
        self.request_id=0
        self.last_digit=None
        self.connection=serial.Serial(port=None,baudrate=baud,timeout=timeout,
                                      write_timeout=timeout,rtscts=False,dsrdtr=False)
        self.connection.dtr=False
        self.connection.rts=False
        self.connection.port=port
        self.connection.open()
        self.connection.reset_input_buffer()

    def predict(self,pixels: torch.Tensor) -> torch.Tensor:
        if pixels.shape!=(784,) or pixels.dtype!=torch.uint8:
            raise ValueError('Expected 784 unsigned 8-bit pixels.')
        if not self.connection.is_open:
            raise RuntimeError('Serial connection is closed; reconnect/reset after a failed request.')
        request_id=self.request_id
        self.request_id=(request_id+1)&255
        packet=request_packet(bytes(pixels.cpu().tolist()),request_id)
        try:
            self.connection.reset_input_buffer()
            if self.connection.write(packet)!=len(packet):
                raise RuntimeError('Incomplete serial write.')
            self.connection.flush()
            response=bytearray()
            deadline=monotonic()+self.timeout
            while len(response)<48:
                remaining=deadline-monotonic()
                if remaining<=0:
                    raise TimeoutError(f'FPGA response timed out ({len(response)}/48 bytes). Check configuration and wiring.')
                self.connection.timeout=remaining
                response.extend(self.connection.read(48-len(response)))
            scores,self.last_digit=decode_response(bytes(response),request_id)
            return scores
        except Exception:
            # Do not silently retry into a partially received frame or old response.
            self.close()
            raise

    def close(self):
        self.connection.close()

    def __enter__(self):
        return self

    def __exit__(self,*args):
        self.close()
