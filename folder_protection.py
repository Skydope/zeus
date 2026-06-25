import os
import subprocess
import stat

def lock_folder(folder_path: str) -> bool:
    """Oculta y quita permisos de la carpeta."""
    if not os.path.exists(folder_path):
        raise FileNotFoundError(f"La ruta especificada no existe: {folder_path}")
        
    if os.name == 'nt':
        # Windows: ATTRIB +h +s +r, luego ICACLS para denegar lectura
        try:
            subprocess.run(['attrib', '+h', '+s', '+r', folder_path], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            # Denegar lectura a Todos los usuarios regulares
            subprocess.run(['icacls', folder_path, '/deny', 'Users:(RX)'], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            return True
        except subprocess.CalledProcessError as e:
            raise RuntimeError(f"Fallo al modificar atributos en Windows: {e.stderr}")
        except Exception as e:
            raise RuntimeError(f"Error inesperado al proteger la carpeta: {e}")
    else:
        # POSIX: cambiar permisos a 000 para bloquear lectura/escritura/ejecución
        try:
            # Primero quitamos los permisos
            os.chmod(folder_path, 0)
            return True
        except PermissionError:
            raise RuntimeError("Permiso denegado. Se requieren privilegios de administrador/root para modificar estos permisos.")
        except Exception as e:
            raise RuntimeError(f"Error inesperado en POSIX: {e}")

def unlock_folder(folder_path: str) -> bool:
    """Restaura permisos de la carpeta."""
    if not os.path.exists(folder_path):
        raise FileNotFoundError(f"La ruta especificada no existe: {folder_path}")
        
    if os.name == 'nt':
        # Windows: ATTRIB -h -s -r, luego remover restricción ICACLS
        try:
            subprocess.run(['attrib', '-h', '-s', '-r', folder_path], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            subprocess.run(['icacls', folder_path, '/remove:d', 'Users'], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            return True
        except subprocess.CalledProcessError as e:
            raise RuntimeError(f"Fallo al restaurar atributos en Windows: {e.stderr}")
        except Exception as e:
            raise RuntimeError(f"Error inesperado al desbloquear: {e}")
    else:
        # POSIX: restaurar permisos (por defecto 755 o similar para directorios)
        try:
            os.chmod(folder_path, stat.S_IRWXU | stat.S_IRGRP | stat.S_IXGRP | stat.S_IROTH | stat.S_IXOTH)
            return True
        except PermissionError:
            raise RuntimeError("Permiso denegado al intentar restaurar la carpeta.")
        except Exception as e:
            raise RuntimeError(f"Error inesperado en POSIX: {e}")
