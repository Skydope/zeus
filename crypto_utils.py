import os
import struct
import hmac
import hashlib
from base64 import b64encode, b64decode
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.backends import default_backend
import cryptography.exceptions

# Constantes del proyecto original
PBKDF2_ITERATIONS = 100000
SALT_SIZE = 32
KEY_SIZE = 32
IV_SIZE = 16
MAC_SIZE = 32

MAGIC_HEADER = b"ZEUS5"


def get_secure_random_bytes(length: int) -> bytes:
    """Genera bytes aleatorios de forma segura."""
    return os.urandom(length)


def derive_keys(password: str, salt: bytes) -> tuple[bytes, bytes]:
    """
    Deriva las claves de cifrado y MAC a partir de la contraseña y una salt.
    """
    kdf_enc = PBKDF2HMAC(
        algorithm=hashes.SHA256(),
        length=KEY_SIZE,
        salt=salt,
        iterations=PBKDF2_ITERATIONS,
        backend=default_backend()
    )
    enc_key = kdf_enc.derive(password.encode('utf-8'))

    kdf_mac = PBKDF2HMAC(
        algorithm=hashes.SHA256(),
        length=KEY_SIZE,
        salt=salt,
        iterations=PBKDF2_ITERATIONS,
        backend=default_backend()
    )
    mac_key = kdf_mac.derive((password + "_mac").encode('utf-8'))

    return enc_key, mac_key


def generate_password_hash(password: str, iterations: int = PBKDF2_ITERATIONS) -> str:
    """Genera un hash para la contraseña maestra."""
    salt = get_secure_random_bytes(SALT_SIZE)
    kdf = PBKDF2HMAC(
        algorithm=hashes.SHA256(),
        length=KEY_SIZE,
        salt=salt,
        iterations=iterations,
        backend=default_backend()
    )
    key = kdf.derive(password.encode('utf-8'))
    
    salt_b64 = b64encode(salt).decode('utf-8')
    hash_b64 = b64encode(key).decode('utf-8')
    return f"PBKDF2$SHA256${iterations}${salt_b64}${hash_b64}"


def verify_password_hash(password: str, stored_hash: str) -> bool:
    """Verifica si la contraseña coincide con el hash almacenado usando comparación en tiempo constante."""
    parts = stored_hash.split('$')
    if len(parts) != 5 or parts[0] != "PBKDF2" or parts[1] != "SHA256":
        return False
        
    iterations = int(parts[2])
    salt = b64decode(parts[3])
    stored_key = b64decode(parts[4])
    
    kdf = PBKDF2HMAC(
        algorithm=hashes.SHA256(),
        length=KEY_SIZE,
        salt=salt,
        iterations=iterations,
        backend=default_backend()
    )
    
    try:
        kdf.verify(password.encode('utf-8'), stored_key)
        return True
    except cryptography.exceptions.InvalidKey:
        return False
    except Exception:
        # Fallback to constant time compare if verify not used
        key = kdf.derive(password.encode('utf-8'))
        return hmac.compare_digest(key, stored_key)


def encrypt_file(input_file: str, output_file: str, password: str) -> bool:
    """
    Cifra un archivo usando AES-256-CBC y HMAC-SHA256.
    Formato: MAGIC(5) | SALT(32) | IV(16) | HMAC(32) | CIPHERTEXT
    """
    salt = get_secure_random_bytes(SALT_SIZE)
    iv = get_secure_random_bytes(IV_SIZE)
    enc_key, mac_key = derive_keys(password, salt)
    
    cipher = Cipher(algorithms.AES(enc_key), modes.CBC(iv), backend=default_backend())
    encryptor = cipher.encryptor()
    
    # Procesar archivo con padding PKCS7
    with open(input_file, 'rb') as f_in:
        plain_data = f_in.read()
    
    # Añadir padding
    pad_len = 16 - (len(plain_data) % 16)
    plain_data += bytes([pad_len] * pad_len)
    
    cipher_text = encryptor.update(plain_data) + encryptor.finalize()
    
    # Calcular HMAC
    h = hmac.new(mac_key, digestmod=hashlib.sha256)
    h.update(salt + iv + cipher_text)
    mac_bytes = h.digest()
    
    with open(output_file, 'wb') as f_out:
        f_out.write(MAGIC_HEADER)
        f_out.write(salt)
        f_out.write(iv)
        f_out.write(mac_bytes)
        f_out.write(cipher_text)
        
    return True


def decrypt_file(input_file: str, output_file: str, password: str) -> bool:
    """
    Descifra un archivo ZEUS5 verificando su integridad.
    """
    with open(input_file, 'rb') as f_in:
        file_bytes = f_in.read()
        
    if len(file_bytes) < 85:
        raise ValueError("File too small to be a valid ZEUS5 archive.")
        
    magic = file_bytes[0:5]
    if magic != MAGIC_HEADER:
        raise ValueError("Invalid file format: expected ZEUS5")
        
    salt = file_bytes[5:37]
    iv = file_bytes[37:53]
    stored_mac = file_bytes[53:85]
    cipher_text = file_bytes[85:]
    
    enc_key, mac_key = derive_keys(password, salt)
    
    # Verificar HMAC
    h = hmac.new(mac_key, digestmod=hashlib.sha256)
    h.update(salt + iv + cipher_text)
    computed_mac = h.digest()
    
    if not hmac.compare_digest(stored_mac, computed_mac):
        raise ValueError("HMAC verification failed - file corrupted or tampered")
        
    # Descifrar
    cipher = Cipher(algorithms.AES(enc_key), modes.CBC(iv), backend=default_backend())
    decryptor = cipher.decryptor()
    padded_plain_data = decryptor.update(cipher_text) + decryptor.finalize()
    
    # Remover padding
    pad_len = padded_plain_data[-1]
    if pad_len < 1 or pad_len > 16:
        raise ValueError("Invalid padding")
        
    plain_data = padded_plain_data[:-pad_len]
    
    with open(output_file, 'wb') as f_out:
        f_out.write(plain_data)
        
    return True


def secure_delete_file(filepath: str, passes: int = 3) -> bool:
    """Sobrescribe un archivo con bytes aleatorios antes de borrarlo."""
    if not os.path.exists(filepath):
        return False
        
    file_size = os.path.getsize(filepath)
    
    for _ in range(passes):
        with open(filepath, 'wb') as f:
            f.write(os.urandom(file_size))
            
    os.remove(filepath)
    return True

