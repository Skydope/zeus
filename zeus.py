import os
import sys
import getpass
import time
from rich.console import Console
from rich.panel import Panel
from rich.prompt import Prompt, IntPrompt
from rich.text import Text
from rich import print as rprint

from core import load_config, ensure_paths, AuthManager, write_activity_log, save_config
from crypto_utils import generate_password_hash, verify_password_hash, encrypt_file, decrypt_file
from folder_protection import lock_folder, unlock_folder

console = Console()

def clear_screen():
    os.system('cls' if os.name == 'nt' else 'clear')

def print_header():
    clear_screen()
    header_text = Text("⚡ ZEUS SECURITY UTILITIES (PYTHON) ⚡", style="bold cyan", justify="center")
    console.print(Panel(header_text, border_style="blue"))
    print()

def get_password(prompt_text: str) -> str:
    # rich.prompt no oculta caracteres por defecto en todas las plataformas igual que getpass
    return getpass.getpass(f"[bold yellow]{prompt_text}: [/bold yellow]")

def setup_master_password(config: dict):
    print_header()
    console.print("[bold cyan]CONFIGURACIÓN INICIAL[/bold cyan]")
    console.print("Es la primera vez que ejecuta este programa. Debe establecer una contraseña maestra.\n")
    
    while True:
        p1 = get_password("Establezca su contraseña maestra")
        if not p1:
            console.print("[red]La contraseña no puede estar vacía.[/red]")
            continue
        p2 = get_password("Confirme su contraseña maestra")
        
        if p1 != p2:
            console.print("[red]Las contraseñas no coinciden.[/red]\n")
            continue
            
        hash_val = generate_password_hash(p1)
        
        hash_file = config["paths"]["hash_file"]
        with open(hash_file, 'w', encoding='utf-8') as f:
            f.write(hash_val)
            
        console.print("[green]Configuración completada con éxito.[/green]")
        write_activity_log("Primera configuración completada - Contraseña maestra establecida", config["paths"]["log_file"])
        time.sleep(2)
        break

def login(config: dict) -> bool:
    auth = AuthManager(config)
    hash_file = config["paths"]["hash_file"]
    
    if not os.path.exists(hash_file):
        setup_master_password(config)
        return True
        
    with open(hash_file, 'r', encoding='utf-8') as f:
        stored_hash = f.read().strip()
        
    while True:
        print_header()
        locked, delay = auth.check_lockout()
        if locked:
            console.print(f"[bold red]Cuenta bloqueada temporalmente. Espere {delay} segundos...[/bold red]")
            time.sleep(delay)
            # Reset attempts after lockout
            if auth.attempts >= auth.max_attempts:
                auth.attempts = 0
            continue
            
        if auth.attempts > 0:
            console.print(f"[yellow]Intento {auth.attempts} de {auth.max_attempts}[/yellow]\n")
            
        console.print("[1] Ingresar contraseña")
        console.print("[0] Salir\n")
        
        choice = Prompt.ask("Opción", choices=["1", "0"], default="1")
        if choice == "0":
            return False
            
        pwd = get_password("Ingrese su contraseña")
        if verify_password_hash(pwd, stored_hash):
            auth.register_attempt(True)
            return True
        else:
            auth.register_attempt(False)
            console.print("[red]Contraseña incorrecta.[/red]")
            time.sleep(1)

def menu_encrypt(config: dict):
    print_header()
    console.print("[bold cyan]ENCRIPTAR ARCHIVO[/bold cyan]\n")
    
    filepath = Prompt.ask("Ruta del archivo a encriptar")
    if not os.path.exists(filepath):
        console.print("[red]El archivo no existe.[/red]")
        time.sleep(2)
        return
        
    pwd = get_password("Contraseña de encriptación")
    if not pwd:
        return
        
    out_file = f"{filepath}.aes"
    console.print("[yellow]Procesando...[/yellow]")
    
    try:
        encrypt_file(filepath, out_file, pwd)
        console.print(f"[green]Archivo encriptado exitosamente:[/green] {out_file}")
        write_activity_log(f"Archivo encriptado: {os.path.basename(filepath)}", config["paths"]["log_file"])
    except Exception as e:
        console.print(f"[red]Error durante la encriptación: {e}[/red]")
        
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_decrypt(config: dict):
    print_header()
    console.print("[bold cyan]DESENCRIPTAR ARCHIVO[/bold cyan]\n")
    
    filepath = Prompt.ask("Ruta del archivo a desencriptar")
    if not os.path.exists(filepath):
        console.print("[red]El archivo no existe.[/red]")
        time.sleep(2)
        return
        
    pwd = get_password("Contraseña de desencriptación")
    if not pwd:
        return
        
    out_file = filepath.replace(".aes", "") if filepath.endswith(".aes") else f"{filepath}.dec"
    console.print("[yellow]Verificando integridad y desencriptando...[/yellow]")
    
    try:
        decrypt_file(filepath, out_file, pwd)
        console.print(f"[green]Archivo desencriptado exitosamente:[/green] {out_file}")
        write_activity_log(f"Archivo desencriptado: {os.path.basename(filepath)}", config["paths"]["log_file"])
    except Exception as e:
        console.print(f"[red]Error: {e}[/red]")
        
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_lock_folder(config: dict):
    print_header()
    console.print("[bold cyan]BLOQUEAR CARPETA[/bold cyan]\n")
    
    folder = Prompt.ask("Ruta de la carpeta a proteger")
    if lock_folder(folder):
        console.print("[green]Carpeta protegida exitosamente.[/green]")
        write_activity_log(f"Carpeta bloqueada: {folder}", config["paths"]["log_file"])
    else:
        console.print("[red]Error al proteger la carpeta.[/red]")
    Prompt.ask("\nPresione Enter para continuar", default="")

def main():
    config = load_config()
    ensure_paths(config)
    
    if not login(config):
        sys.exit(0)
        
    while True:
        print_header()
        menu_text = (
            "[1] Encriptar archivo (AES-256 + HMAC)\n"
            "[2] Desencriptar archivo\n"
            "[3] Bloquear carpeta\n"
            "[4] Salir"
        )
        console.print(Panel(menu_text, title="Menú Principal", border_style="green"))
        
        choice = Prompt.ask("\nSeleccione una opción", choices=["1", "2", "3", "4"])
        
        if choice == "1":
            menu_encrypt(config)
        elif choice == "2":
            menu_decrypt(config)
        elif choice == "3":
            menu_lock_folder(config)
        elif choice == "4":
            console.print("[yellow]Saliendo...[/yellow]")
            break

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nSaliendo...")
        sys.exit(0)
