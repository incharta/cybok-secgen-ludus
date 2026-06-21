#!/usr/bin/env python3
import os
import sys
import ssl
import json
import urllib.request
import urllib.parse
import urllib.error
def _ctx():
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    return ctx
def main():
    if len(sys.argv) < 2:
        print("uso: cybok_notes.py <vmid> [reboot]   (descricao via stdin)",
              file=sys.stderr)
        sys.exit(2)
    vmid = sys.argv[1].split("/")[-1]
    do_reboot = len(sys.argv) > 2 and sys.argv[2].lower() == "reboot"
    try:
        host = os.environ["PVE_HOST"]
        user = os.environ["PVE_USER"]
        pw = os.environ["PVE_PASS"]
    except KeyError as e:
        print(f"[!] Variavel de ambiente em falta: {e}", file=sys.stderr)
        sys.exit(2)
    node = os.environ.get("PVE_NODE", "pve")
    desc = sys.stdin.read() if not sys.stdin.isatty() else ""
    ctx = _ctx()
    api = f"https://{host}/api2/json"
    data = urllib.parse.urlencode({"username": user, "password": pw}).encode()
    try:
        r = json.load(urllib.request.urlopen(
            urllib.request.Request(api + "/access/ticket", data=data), context=ctx))
    except Exception as e:
        print(f"[!] Falha na autenticacao a API Proxmox: {e}", file=sys.stderr)
        sys.exit(1)
    ticket = r["data"]["ticket"]
    csrf = r["data"]["CSRFPreventionToken"]
    rc = 0
    if desc.strip():
        body = urllib.parse.urlencode({"description": desc}).encode()
        req = urllib.request.Request(
            api + f"/nodes/{node}/qemu/{vmid}/config", data=body, method="PUT")
        req.add_header("Cookie", "PVEAuthCookie=" + ticket)
        req.add_header("CSRFPreventionToken", csrf)
        try:
            resp = urllib.request.urlopen(req, context=ctx)
            print(f"[+] Notas da VM {vmid} escritas no Proxmox (status {resp.status}).")
        except urllib.error.HTTPError as e:
            print(f"[!] Falha a escrever notas: {e.code} {e.read().decode()[:200]}",
                  file=sys.stderr)
            rc = 1
    if do_reboot:
        req = urllib.request.Request(
            api + f"/nodes/{node}/qemu/{vmid}/status/reboot", data=b"", method="POST")
        req.add_header("Cookie", "PVEAuthCookie=" + ticket)
        req.add_header("CSRFPreventionToken", csrf)
        try:
            resp = urllib.request.urlopen(req, context=ctx)
            print(f"[+] Reboot da VM {vmid} pedido (status {resp.status}) "
                  f"-> ambiente grafico vai subir.")
        except urllib.error.HTTPError as e:
            print(f"[!] Falha a reiniciar: {e.code} {e.read().decode()[:200]}",
                  file=sys.stderr)
            rc = 1
    sys.exit(rc)
if __name__ == "__main__":
    main()
