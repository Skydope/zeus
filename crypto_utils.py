import os
import secrets
import hmac
import hashlib
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives import padding
from cryptography.hazmat.backends import default_backend

# ZEUS5 Header format
MAGIC_HEADER = b'ZEUS5'
SALT_SIZE = 32
IV_SIZE = 16
HMAC_SIZE = 32
CHUNK_SIZE = 64 * 1024  # 64 KB

def generate_password_hash(password: str) -> str:
    salt = secrets.token_bytes(SALT_SIZE)
    key = hashlib.pbkdf2_hmac('sha256', password.encode('utf-8'), salt, 100000, dklen=32)
    return salt.hex() + ":" + key.hex()

def verify_password_hash(password: str, stored_hash: str) -> bool:
    try:
        salt_hex, key_hex = stored_hash.split(':')
        salt = bytes.fromhex(salt_hex)
        expected_key = bytes.fromhex(key_hex)
        key = hashlib.pbkdf2_hmac('sha256', password.encode('utf-8'), salt, 100000, dklen=32)
        return hmac.compare_digest(key, expected_key)
    except Exception:
        return False

def derive_encryption_keys(password: str, salt: bytes):
    master_key = hashlib.pbkdf2_hmac('sha256', password.encode('utf-8'), salt, 100000, dklen=64)
    enc_key = master_key[:32]
    mac_key = master_key[32:]
    return enc_key, mac_key

def encrypt_file(filepath: str, out_filepath: str, password: str):
    salt = secrets.token_bytes(SALT_SIZE)
    iv = secrets.token_bytes(IV_SIZE)
    
    enc_key, mac_key = derive_encryption_keys(password, salt)
    
    cipher = Cipher(algorithms.AES(enc_key), modes.CBC(iv), backend=default_backend())
    encryptor = cipher.encryptor()
    
    padder = padding.PKCS7(algorithms.AES.block_size).padder()
    h = hmac.new(mac_key, digestmod=hashlib.sha256)
    
    with open(filepath, 'rb') as f_in, open(out_filepath, 'wb') as f_out:
        # Escribimos el header primero pero dejamos espacio para el HMAC
        f_out.write(MAGIC_HEADER)
        f_out.write(salt)
        f_out.write(iv)
        f_out.write(b'\x00' * HMAC_SIZE)  # Placeholder for HMAC
        
        while True:
            chunk = f_in.read(CHUNK_SIZE)
            if len(chunk) == 0:
                break
            padded_chunk = padder.update(chunk)
            ct_chunk = encryptor.update(padded_chunk)
            f_out.write(ct_chunk)
            h.update(ct_chunk)
            
        padded_chunk = padder.finalize()
        ct_chunk = encryptor.update(padded_chunk) + encryptor.finalize()
        f_out.write(ct_chunk)
        h.update(ct_chunk)
        
        mac = h.digest()
        
        # Volvemos al inicio para escribir el HMAC
        f_out.seek(len(MAGIC_HEADER) + SALT_SIZE + IV_SIZE)
        f_out.write(mac)

def decrypt_file(filepath: str, out_filepath: str, password: str):
    with open(filepath, 'rb') as f_in:
        header = f_in.read(len(MAGIC_HEADER))
        if header != MAGIC_HEADER:
            raise ValueError("El archivo no es un archivo ZEUS5 válido.")
            
        salt = f_in.read(SALT_SIZE)
        iv = f_in.read(IV_SIZE)
        stored_mac = f_in.read(HMAC_SIZE)
        
        enc_key, mac_key = derive_encryption_keys(password, salt)
        
        # First pass: verify MAC
        h = hmac.new(mac_key, digestmod=hashlib.sha256)
        data_start_pos = f_in.tell()
        
        while True:
            chunk = f_in.read(CHUNK_SIZE)
            if len(chunk) == 0:
                break
            h.update(chunk)
            
        if not hmac.compare_digest(h.digest(), stored_mac):
            raise ValueError("HMAC verification failed. Incorrect password or corrupted file.")
            
        # Second pass: decrypt
        f_in.seek(data_start_pos)
        cipher = Cipher(algorithms.AES(enc_key), modes.CBC(iv), backend=default_backend())
        decryptor = cipher.decryptor()
        unpadder = padding.PKCS7(algorithms.AES.block_size).unpadder()
        
        with open(out_filepath, 'wb') as f_out:
            while True:
                chunk = f_in.read(CHUNK_SIZE)
                if len(chunk) == 0:
                    break
                pt_padded = decryptor.update(chunk)
                pt = unpadder.update(pt_padded)
                f_out.write(pt)
                
            pt_padded = decryptor.finalize()
            pt = unpadder.update(pt_padded) + unpadder.finalize()
            f_out.write(pt)
