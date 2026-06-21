#!/usr/bin/env python3
import sys
import json
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path
TARGET_KAS = {
    "AB":  "KA06_Adversarial_Behaviours",
    "MAT": "KA05_Malware_Attack_Technology",
    "NS":  "KA16_Network_Security",
    "SS":  "KA13_Software_Security",
}
NS = {"sg": "http://www.github/cliffe/SecGen/scenario"}
def find_xml_files(root_dir: Path):
    module_xmls = list(root_dir.glob("modules/**/secgen_metadata.xml"))
    scenario_xmls = list(root_dir.glob("scenarios/**/*.xml"))
    return module_xmls, scenario_xmls
def extract_cybok_from_xml(xml_path: Path):
    try:
        tree = ET.parse(xml_path)
    except ET.ParseError:
        return []
    root = tree.getroot()
    results = []
    cybok_elements = (
        root.findall(".//sg:CyBOK", NS) +
        root.findall(".//CyBOK")
    )
    skip_tags_local = {"video", "reading"}
    def belongs_to_skipped_parent(el, root):
        parent_map = {child: parent for parent in root.iter() for child in parent}
        cur = el
        while cur in parent_map:
            cur = parent_map[cur]
            tag_local = cur.tag.split("}")[-1]
            if tag_local in skip_tags_local:
                return True
        return False
    for el in cybok_elements:
        if belongs_to_skipped_parent(el, root):
            continue
        ka = el.attrib.get("KA", "").strip()
        topic = el.attrib.get("topic", "").strip()
        keywords = []
        for kw in list(el):
            tag_local = kw.tag.split("}")[-1]
            if tag_local == "keyword" and kw.text:
                keywords.append(kw.text.strip())
        if ka:
            results.append({"ka": ka, "topic": topic, "keywords": keywords})
    return results
def main():
    secgen_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "SecGen"
    if not secgen_dir.exists():
        print(f"[!] Diretoria não encontrada: {secgen_dir}")
        sys.exit(1)
    print(f"[+] A varrer SecGen em: {secgen_dir}")
    module_xmls, scenario_xmls = find_xml_files(secgen_dir)
    print(f"[+] Módulos encontrados:  {len(module_xmls)}")
    print(f"[+] Cenários encontrados: {len(scenario_xmls)}")
    inventory = {"modules": [], "scenarios": [], "summary": {}}
    by_ka_modules = defaultdict(list)
    by_ka_scenarios = defaultdict(list)
    target_scenarios = defaultdict(list)  
    for xml in module_xmls:
        rel = str(xml.relative_to(secgen_dir))
        cybok = extract_cybok_from_xml(xml)
        entry = {"path": rel, "cybok": cybok}
        inventory["modules"].append(entry)
        for c in cybok:
            by_ka_modules[c["ka"]].append(rel)
    for xml in scenario_xmls:
        rel = str(xml.relative_to(secgen_dir))
        cybok = extract_cybok_from_xml(xml)
        entry = {"path": rel, "cybok": cybok}
        inventory["scenarios"].append(entry)
        for c in cybok:
            by_ka_scenarios[c["ka"]].append(rel)
            if c["ka"] in TARGET_KAS:
                target_scenarios[c["ka"]].append(rel)
    summary = {
        "total_modules": len(module_xmls),
        "total_scenarios": len(scenario_xmls),
        "modules_with_cybok": sum(1 for m in inventory["modules"] if m["cybok"]),
        "scenarios_with_cybok": sum(1 for s in inventory["scenarios"] if s["cybok"]),
        "by_ka_all": {ka: len(set(v)) for ka, v in sorted(by_ka_scenarios.items())},
        "target_kas": {
            ka_secgen: {
                "name": ka_proj,
                "scenarios_count": len(set(target_scenarios.get(ka_secgen, []))),
                "scenarios": sorted(set(target_scenarios.get(ka_secgen, []))),
            }
            for ka_secgen, ka_proj in TARGET_KAS.items()
        },
    }
    inventory["summary"] = summary
    out_file = Path("cybok_inventory.json")
    out_file.write_text(json.dumps(inventory, indent=2, ensure_ascii=False))
    print("\n=========== COBERTURA GERAL POR KA ===========")
    for ka, count in sorted(summary["by_ka_all"].items()):
        marker = " ★" if ka in TARGET_KAS else ""
        print(f"  {ka:5s}  cenários: {count:3d}{marker}")
    print(f"\n  Módulos com tags CyBOK : {summary['modules_with_cybok']} / {summary['total_modules']}")
    print(f"  Cenários com tags CyBOK: {summary['scenarios_with_cybok']} / {summary['total_scenarios']}")
    print("\n=========== KAs ALVO DO PROJETO ===========")
    for ka_secgen, info in summary["target_kas"].items():
        print(f"\n  {ka_secgen} ({info['name']}): {info['scenarios_count']} cenários")
        for s in info["scenarios"][:8]:
            print(f"      - {s}")
        if len(info["scenarios"]) > 8:
            print(f"      ... e mais {len(info['scenarios']) - 8}")
    print(f"\n[+] Inventário detalhado guardado em: {out_file.resolve()}")
if __name__ == "__main__":
    main()
