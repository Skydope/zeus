import os
import subprocess
import stat

def lock_folder(folder_path: str) -> bool:
    """Oculta y quita permisos de la carpeta."""
    if not os.path.exists(folder_path):
        return False
        
    if os.name == 'nt':
        # Windows: ATTRIB +h +s +r, luego ICACLS para denegar lectura
        try:
            subprocess.run(['attrib', '+h', '+s', '+r', folder_path], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            # Denegar lectura a Users
            subprocess.run(['icacls', folder_path, '/deny', 'Users:(RX)'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return True
        except Exception:
            return False
    else:
        # POSIX: cambiar permisos a 000 y renombrar con '.' para ocultar si no lo está
        try:
            # Primero quitamos los permisos
            os.chmod(folder_path, 0)
            
            # Ocultamos si no empieza con punto (opcional, puede romper rutas si se renombra)
            # Para este puerto básico, solo quitamos permisos para que nadie pueda entrar o leer.
            return True
        except Exception:
            return False

def unlock_folder(folder_path: str) -> bool:
    """Restaura permisos de la carpeta."""
    if not os.path.exists(folder_path):
        return False
        
    if os.name == 'nt':
        # Windows: ATTRIB -h -s -r, luego remover restricción ICACLS
        try:
            subprocess.run(['attrib', '-h', '-s', '-r', folder_path], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(['icacls', folder_path, '/remove:d', 'Users'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return True
        except Exception:
            return False
    else:
        # POSIX: restaurar permisos (por defecto 755 o similar para directorios)
        try:
            os.chmod(folder_path, stat.S_IRWXU | stat.S_IRGRP | stat.S_IXGRP | stat.S_IROTH | stat.S_IXOTH)
            return True
        except Exception:
            return False
