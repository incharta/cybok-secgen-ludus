#!/usr/bin/env python3
import argparse
import json
import sys
import random
import xml.etree.ElementTree as ET
from pathlib import Path
INV = Path.home() / "cybok_inventory.json"
SECGEN = Path.home() / "SecGen"
KA_LABEL = {
    "MAT": "KA05 - Malware & Attack Technology",
    "AB":  "KA06 - Adversarial Behaviours",
    "SS":  "KA13 - Software Security",
    "NS":  "KA16 - Network Security",
}
KA_ALIASES = {
    "KA05": "MAT", "MAT": "MAT",
    "KA06": "AB",  "AB":  "AB",
    "KA13": "SS",  "SS":  "SS",
    "KA16": "NS",  "NS":  "NS",
}
def err(msg="", end="\n"):
    sys.stderr.write(msg + end)
    sys.stderr.flush()
def localname(tag):
    return tag.split("}")[-1]
def is_single_debian(rel):
    if "labtainers" in rel:
        return False
    path = SECGEN / rel
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return False
    systems = [c for c in root if localname(c.tag) == "system"]
    if len(systems) != 1:
        return False
    for child in systems[0]:
        if localname(child.tag) == "base":
            return child.attrib.get("distro", "").lower().startswith("debian")
    return False
def ask(prompt):
    err(prompt, end="")
    line = sys.stdin.readline()
    if not line:
        err("\n[!] Sem input. Abortado.")
        sys.exit(1)
    return line.strip()
def main():
    ap = argparse.ArgumentParser(
        description="Seletor de cenario SecGen por Knowledge Area do CyBOK.")
    ap.add_argument("ka", nargs="?", default=None,
                    help="KA: KA05/KA06/KA13/KA16 ou MAT/AB/SS/NS (opcional)")
    ap.add_argument("--seed", type=int, default=None,
                    help="seed para escolha de cenario aleatoria reproducivel (nao-interativa)")
    args = ap.parse_args()
    if args.seed is not None:
        random.seed(args.seed)
    if not INV.exists():
        err(f"[!] Inventario nao encontrado: {INV}")
        err("    Corre primeiro o scanner (script.py) para o gerar.")
        sys.exit(1)
    inv = json.loads(INV.read_text())
    target = inv.get("summary", {}).get("target_kas", {})
    eligible = {}
    for ka, info in target.items():
        scens = sorted({s for s in info.get("scenarios", []) if is_single_debian(s)})
        if scens:
            eligible[ka] = scens
    if not eligible:
        err("[!] Nenhuma KA com cenarios single-Debian elegiveis.")
        sys.exit(1)
    preset = None
    if args.ka and args.ka.strip():
        preset = KA_ALIASES.get(args.ka.strip().upper())
        if preset is None:
            err(f"[!] KA desconhecida: {args.ka} (usa KA05/KA06/KA13/KA16 ou MAT/AB/SS/NS)")
            sys.exit(1)
        if preset not in eligible:
            err(f"[!] A KA {args.ka} nao tem cenarios single-Debian elegiveis.")
            sys.exit(1)
    if preset:
        ka = preset
    else:
        kas = list(eligible.keys())
        err("\n=== Selecao de Knowledge Area (CyBOK) ===")
        err("Apenas KAs com cenarios que criam UMA maquina Debian:\n")
        for i, k in enumerate(kas, 1):
            err(f"  {i}) {KA_LABEL.get(k, k)}   [{len(eligible[k])} cenarios]")
        err("")
        while True:
            sel = ask("Escolhe a KA (numero): ")
            if sel.isdigit() and 1 <= int(sel) <= len(kas):
                ka = kas[int(sel) - 1]
                break
            err("[!] Opcao invalida.")
    scens = eligible[ka]
    if args.seed is not None:
        chosen = random.choice(scens)
        err(f"\n=== {KA_LABEL.get(ka, ka)} - {len(scens)} cenarios single-Debian ===")
        err(f"[seed={args.seed}] cenario escolhido automaticamente.")
    else:
        err(f"\n=== {KA_LABEL.get(ka, ka)} - {len(scens)} cenarios single-Debian ===")
        err("  0) ALEATORIO")
        for i, s in enumerate(scens, 1):
            err(f"  {i}) {s}")
        err("")
        while True:
            sel = ask("Escolhe o cenario (numero, 0=aleatorio): ")
            if sel.isdigit() and 0 <= int(sel) <= len(scens):
                chosen = random.choice(scens) if int(sel) == 0 else scens[int(sel) - 1]
                break
            err("[!] Opcao invalida.")
    err(f"\n[+] Cenario escolhido: {chosen}\n")
    print(chosen)  
if __name__ == "__main__":
    main()
