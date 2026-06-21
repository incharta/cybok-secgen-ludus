# Pipeline CyBOK → SecGen → Ludus

Esta pipeline cria automaticamente **cyber ranges** de treino a partir de uma
**competência do CyBOK**. O utilizador escolhe uma Knowledge Area (KA) e o sistema
trata de tudo: cria a máquina vulnerável, transforma-a em template e monta uma
range no Ludus com o alvo e uma máquina atacante (Kali).

## Como funciona

1. **Escolha da competência.** O utilizador corre um comando e escolhe uma KA do
   CyBOK (ex.: KA13 — Software Security).

2. **Seleção do cenário.** A pipeline procura, no inventário do SecGen, os cenários
   associados a essa KA que criam uma única máquina Debian, e escolhe um.

3. **Criação da máquina vulnerável.** O SecGen constrói essa máquina no Proxmox,
   já com a vulnerabilidade do cenário injetada e o ambiente gráfico pronto.

4. **Conversão em template.** A máquina é desligada e convertida num template do
   Proxmox. Se já existir um template para aquele cenário, é reutilizado (não se
   volta a construir).

5. **Criação da range no Ludus.** O Ludus monta uma range isolada (rede própria,
   router e acesso por WireGuard) com duas máquinas na mesma rede:
   - o **alvo** (o template vulnerável que acabou de ser criado);
   - um **atacante Kali**, a partir de um template já existente.

## Como correr

Na máquina onde está o SecGen:

```
./run-cybok-proxmox.sh KA13            # cria apenas a máquina vulnerável
./run-cybok-proxmox.sh --deploy KA13   # faz tudo até à range no Ludus
```

## As três ferramentas

- **CyBOK** — o quadro de competências de cibersegurança, é o ponto de partida
  (o utilizador escolhe a competência).
- **SecGen** — gera as máquinas vulneráveis a partir de cenários.
- **Ludus** — orquestra a range no Proxmox.
