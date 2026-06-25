import os
import sys
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))
from crypto_utils import generate_password_hash, verify_password_hash, encrypt_file, decrypt_file

def test_password_hashing():
    pwd = "my_super_secret_password"
    hashed = generate_password_hash(pwd, iterations=1000)
    assert verify_password_hash(pwd, hashed) == True
    assert verify_password_hash("wrong", hashed) == False
    print("Password hashing works.")

def test_file_encryption():
    pwd = "file_password"
    input_file = "test_in.txt"
    enc_file = "test_in.aes"
    dec_file = "test_out.txt"
    
    with open(input_file, "wb") as f:
        f.write(b"Hello World!" * 100)
        
    encrypt_file(input_file, enc_file, pwd)
    decrypt_file(enc_file, dec_file, pwd)
    
    with open(input_file, "rb") as f1, open(dec_file, "rb") as f2:
        assert f1.read() == f2.read()
        
    os.remove(input_file)
    os.remove(enc_file)
    os.remove(dec_file)
    print("File encryption/decryption works.")

if __name__ == "__main__":
    test_password_hashing()
    test_file_encryption()
