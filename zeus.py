import os
import sys
import getpass
import time
import click
from rich.console import Console
from rich.panel import Panel
from rich.prompt import Prompt
from rich.text import Text

from core import load_config, ensure_paths, AuthManager, write_activity_log, load_registry, save_registry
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
    return getpass.getpass(f"{prompt_text}: ")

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

def do_encrypt(filepath, pwd, config):
    if not os.path.exists(filepath):
        console.print("[red]El archivo no existe.[/red]")
        return False
    out_file = f"{filepath}.aes"
    try:
        encrypt_file(filepath, out_file, pwd)
        console.print(f"[green]Archivo encriptado exitosamente:[/green] {out_file}")
        write_activity_log(f"Archivo encriptado: {os.path.basename(filepath)}", config["paths"]["log_file"])
        return True
    except Exception as e:
        console.print(f"[red]Error durante la encriptación: {e}[/red]")
        return False

def do_decrypt(filepath, pwd, config):
    if not os.path.exists(filepath):
        console.print("[red]El archivo no existe.[/red]")
        return False
    out_file = filepath.replace(".aes", "") if filepath.endswith(".aes") else f"{filepath}.dec"
    try:
        decrypt_file(filepath, out_file, pwd)
        console.print(f"[green]Archivo desencriptado exitosamente:[/green] {out_file}")
        write_activity_log(f"Archivo desencriptado: {os.path.basename(filepath)}", config["paths"]["log_file"])
        return True
    except Exception as e:
        console.print(f"[red]Error: {e}[/red]")
        return False

# INTERACTIVE MENUS
def menu_encrypt(config: dict):
    print_header()
    console.print("[bold cyan]ENCRIPTAR ARCHIVO[/bold cyan]\n")
    filepath = Prompt.ask("Ruta del archivo a encriptar")
    pwd = get_password("Contraseña de encriptación")
    if pwd:
        console.print("[yellow]Procesando...[/yellow]")
        do_encrypt(filepath, pwd, config)
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_decrypt(config: dict):
    print_header()
    console.print("[bold cyan]DESENCRIPTAR ARCHIVO[/bold cyan]\n")
    filepath = Prompt.ask("Ruta del archivo a desencriptar")
    pwd = get_password("Contraseña de desencriptación")
    if pwd:
        console.print("[yellow]Verificando integridad y desencriptando...[/yellow]")
        do_decrypt(filepath, pwd, config)
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_lock_folder(config: dict):
    print_header()
    console.print("[bold cyan]BLOQUEAR CARPETA[/bold cyan]\n")
    folder = Prompt.ask("Ruta de la carpeta a proteger")
    try:
        if lock_folder(folder):
            console.print("[green]Carpeta protegida exitosamente.[/green]")
            write_activity_log(f"Carpeta bloqueada: {folder}", config["paths"]["log_file"])
            reg = load_registry(config)
            reg["folders"].append({"path": folder, "status": "locked"})
            save_registry(config, reg)
    except Exception as e:
        console.print(f"[bold red]Error al proteger la carpeta: {e}[/bold red]")
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_unlock_folder(config: dict):
    print_header()
    console.print("[bold cyan]DESBLOQUEAR CARPETA[/bold cyan]\n")
    folder = Prompt.ask("Ruta de la carpeta a desbloquear")
    try:
        if unlock_folder(folder):
            console.print("[green]Carpeta desbloqueada exitosamente.[/green]")
            write_activity_log(f"Carpeta desbloqueada: {folder}", config["paths"]["log_file"])
            reg = load_registry(config)
            for f in reg["folders"]:
                if f["path"] == folder:
                    f["status"] = "unlocked"
            save_registry(config, reg)
    except Exception as e:
        console.print(f"[bold red]Error al desbloquear la carpeta: {e}[/bold red]")
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_change_password(config: dict):
    print_header()
    console.print("[bold cyan]CAMBIAR CONTRASEÑA MAESTRA[/bold cyan]\n")
    
    hash_file = config["paths"]["hash_file"]
    with open(hash_file, 'r', encoding='utf-8') as f:
        stored_hash = f.read().strip()
        
    while True:
        pwd = get_password("Contraseña actual (deje en blanco para cancelar)")
        if not pwd:
            console.print("[yellow]Operación cancelada.[/yellow]")
            break
            
        if verify_password_hash(pwd, stored_hash):
            new_pwd = get_password("Nueva contraseña")
            new_pwd2 = get_password("Confirme nueva contraseña")
            if new_pwd == new_pwd2:
                new_hash = generate_password_hash(new_pwd)
                with open(hash_file, 'w', encoding='utf-8') as f:
                    f.write(new_hash)
                console.print("[green]Contraseña cambiada exitosamente.[/green]")
                write_activity_log("Contraseña maestra actualizada", config["paths"]["log_file"])
                break
            else:
                console.print("[red]Las contraseñas no coinciden. Intente nuevamente.[/red]")
        else:
            console.print("[red]Contraseña actual incorrecta. Intente nuevamente.[/red]")
    Prompt.ask("\nPresione Enter para continuar", default="")

def menu_view_logs(config: dict):
    print_header()
    console.print("[bold cyan]VER LOGS DE ACTIVIDAD[/bold cyan]\n")
    log_file = config["paths"]["log_file"]
    if os.path.exists(log_file):
        with open(log_file, 'r', encoding='utf-8') as f:
            console.print(f.read())
    else:
        console.print("[yellow]No hay logs registrados.[/yellow]")
    Prompt.ask("\nPresione Enter para continuar", default="")

def interactive_mode(config: dict):
    if not login(config):
        sys.exit(0)
        
    while True:
        print_header()
        menu_text = (
            "[1] Encriptar archivo\n"
            "[2] Desencriptar archivo\n"
            "[3] Bloquear carpeta\n"
            "[4] Desbloquear carpeta\n"
            "[5] Cambiar contraseña maestra\n"
            "[6] Ver logs de actividad\n"
            "[0] Salir"
        )
        console.print(Panel(menu_text, title="Menú Principal", border_style="green"))
        
        choice = Prompt.ask("\nSeleccione una opción", choices=["1", "2", "3", "4", "5", "6", "0"])
        
        if choice == "1":
            menu_encrypt(config)
        elif choice == "2":
            menu_decrypt(config)
        elif choice == "3":
            menu_lock_folder(config)
        elif choice == "4":
            menu_unlock_folder(config)
        elif choice == "5":
            menu_change_password(config)
        elif choice == "6":
            menu_view_logs(config)
        elif choice == "0":
            console.print("[yellow]Saliendo...[/yellow]")
            break

# CLI CONFIG
@click.group(invoke_without_command=True)
@click.pass_context
def cli(ctx):
    config = load_config()
    ensure_paths(config)
    ctx.obj = config
    
    if ctx.invoked_subcommand is None:
        interactive_mode(config)

@cli.command()
@click.option('-f', '--file', required=True, help='Ruta del archivo a encriptar')
@click.option('-p', '--password', prompt=True, hide_input=True, help='Contraseña de encriptación')
@click.pass_obj
def encrypt(config, file, password):
    if do_encrypt(file, password, config):
        sys.exit(0)
    sys.exit(1)

@cli.command()
@click.option('-f', '--file', required=True, help='Ruta del archivo a desencriptar')
@click.option('-p', '--password', prompt=True, hide_input=True, help='Contraseña de desencriptación')
@click.pass_obj
def decrypt(config, file, password):
    if do_decrypt(file, password, config):
        sys.exit(0)
    sys.exit(1)

if __name__ == "__main__":
    try:
        cli()
    except KeyboardInterrupt:
        print("\nSaliendo...")
        sys.exit(0)
