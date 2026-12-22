[English](README.md) | **Português**

<div align="center">

<img src="docs/images/icon.png" width="128" alt="Ícone do Ledge">

# Ledge

**Uma prateleira para tudo o que você arrasta.**

Guarde arquivos, textos e links na borda da tela enquanto chega aonde precisa.<br>
Um app nativo para macOS feito em Swift, SwiftUI e Liquid Glass.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-1f6bfa)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Versão 0.5.1](https://img.shields.io/badge/vers%C3%A3o-0.5.1-blue)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-green)

**[Site](https://lucasruon.github.io/ledge/?lang=pt)** · **[Download](https://github.com/LucasRuon/ledge/releases/latest)**

</div>

> **Status:** prévia inicial (0.5). O nome é provisório.

## Por quê

Arrastar e soltar no Mac complica quando o destino está longe: outro Space, um app
em tela cheia, uma pasta escondida atrás de três janelas. Você acaba segurando o
botão do mouse enquanto troca de janela. O Ledge dá um lugar para o item descansar.

1. **Comece a arrastar** qualquer coisa. O Ledge aparece na borda da tela.
2. **Solte** na prateleira. Seu mouse fica livre.
3. Vá aonde precisar e **arraste para fora** de novo.

## Recursos

- Prateleira em **Liquid Glass nativo** que acompanha você entre Spaces e apps em tela cheia.
- **Fora do caminho quando vazia:** oculta até você arrastar algo, e na tela até você tirar tudo
  (ou oculta entre arrastes também, se preferir). Aparência clara, escura ou do sistema.
- **Aparece do seu jeito:** quando um arraste começa, ao lado do ponteiro, só na borda
  da tela ou só com um atalho. Esquerda ou direita; topo, centro ou base; três tamanhos.
- **Guarda de tudo:** arquivos e pastas (por referência, então ficam onde estão),
  imagens e arquivos prometidos por apps como o Fotos, trechos de texto e links.
- **Pilhas:** arquivos soltos juntos viajam juntos. Separe ou junte quando quiser.
- **Visualização Rápida**, Abrir com, Mostrar no Finder, Copiar e Compartilhar. O clique forte faz o
  que você escolher (Visualização Rápida, selecionar tudo, mostrar no Finder ou fixar), com retorno tátil opcional.
- **Menu da janela** na própria prateleira: posição (borda × topo/centro/base) e tamanho (pequeno,
  normal, grande; crescer com os itens ou ficar com tamanho para três).
- **Fixe** itens para que fiquem depois de arrastados ou de “Remover tudo”. **⌘Z** restaura.
- **Renomear, Mover para… e Copiar para…** direto da prateleira.
- **Vários jeitos de adicionar:** menu Serviços (“Adicionar ao Ledge”), *Abrir com › Ledge* no
  Finder, soltar no ícone da barra de menus, **⌘V** na prateleira, **⌘C duas vezes** em qualquer app (opcional),
  fotos e digitalizações do **iPhone ou iPad** (Câmera de Continuidade), PDFs de qualquer **janela de impressão**
  e **Compartilhar › Ledge** no menu de compartilhar de qualquer app.
- **Ações no app Atalhos:** adicione arquivos, texto, links ou a área de transferência, mostre, oculte,
  restaure, limpe e obtenha os arquivos da prateleira pelo app Atalhos, pelo Spotlight ou pela Siri.
- **Arraste para fora do seu jeito:** segure fn ao soltar para manter (ou remover) o item só desta vez, e
  ofereça imagens também em PNG ou JPEG, se quiser.
- **Atalho personalizável** para mostrar ou ocultar a prateleira.
- **Apps ignorados** e uma tecla para segurar (fn ou Shift) que mantém a prateleira longe.
- **Inglês e português (Brasil).** Segue o macOS ou a sua escolha em Ajustes.
- **VoiceOver:** cada item é lido pelo que é (arquivo, pilha, texto ou link; fixado), com abrir,
  Visualização Rápida, mostrar no Finder, copiar, fixar, separar e remover como ações.
- **Privado:** sem análises, sem contas, sem acesso à internet. A única exceção é uma verificação
  diária opcional, desligada por padrão, que pergunta ao GitHub qual é a versão mais recente; o Ledge nunca instala nada sozinho.

### Teclado (com a prateleira em foco)

| Tecla | Ação |
|---|---|
| Espaço | Visualização Rápida |
| Return | Abrir |
| ⌘C / ⌘V | Copiar item / adicionar da área de transferência |
| Delete | Remover |
| ⌘Z | Restaurar itens removidos |
| ↑ ↓ | Mover a seleção |
| Esc | Ocultar |

O atalho global para mostrar ou ocultar a prateleira é <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Espaço</kbd> por padrão.

## Instalação

Baixe a [versão mais recente](https://github.com/LucasRuon/ledge/releases/latest), abra o .dmg e arraste o
**Ledge** para Aplicativos. As prévias ainda não são notarizadas: na primeira vez o macOS bloqueia
o app; abra **Ajustes do Sistema › Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.

Ou compile você mesmo (Xcode 26 ou mais recente):

```sh
git clone https://github.com/LucasRuon/ledge
cd ledge
./scripts/build.sh --install   # gera build/Ledge.app e copia para /Applications
./scripts/build.sh --test      # roda o autoteste embutido
bash Tests/signing-tests.sh    # testa o script do certificado e a escolha da assinatura (keychains temporários)
./scripts/screenshots.sh       # refaz as capturas do site (pede Gravação de Tela uma vez)
```

## Automação

No app **Atalhos**, procure por “Ledge”: *Adicionar arquivos ao Ledge*, *Adicionar texto ao Ledge*,
*Adicionar link ao Ledge*, *Adicionar a área de transferência ao Ledge*, *Mostrar o Ledge*, *Ocultar o Ledge*,
*Restaurar itens removidos*, *Limpar o Ledge* e *Obter arquivos do Ledge*. “Mostrar o Ledge”,
“Adicionar a área de transferência ao Ledge” e “Restaurar itens removidos no Ledge” também funcionam no
Spotlight e na Siri, sem configurar nada.

O Ledge também responde a links `ledge://`, para scripts e lançadores:

| URL | Faz |
|---|---|
| `ledge://show` · `hide` · `toggle` | Mostra, oculta ou alterna a prateleira |
| `ledge://add?text=Olá` | Adiciona um trecho de texto |
| `ledge://add?url=https://example.com` | Adiciona um link |
| `ledge://add?path=/caminho/a&path=/caminho/b` | Adiciona arquivos existentes (vários viram pilha) |
| `ledge://clipboard` | Adiciona o que está copiado |
| `ledge://restore` · `clear` | Restaura removidos · remove os não fixados |

No terminal: `open -a Ledge arquivo.pdf` ou `open "ledge://add?text=Oi"`.

## Publicar uma versão

Aumente `CFBundleShortVersionString` (e `CFBundleVersion`) em `Resources/Info.plist` e adicione
`docs/releases/<versão>.md` no mesmo pull request. A verificação do pull request gera um DMG de teste;
depois do merge, o GitHub Actions gera o DMG assinado com o certificado "Ledge" e publica a versão.
O certificado vem de dois secrets do repositório, configurados uma vez a partir dos arquivos criados por
`scripts/make-signing-cert.sh`:

```sh
base64 -i ~/Documents/Ledge-assinatura/ledge-assinatura.p12 | gh secret set LEDGE_SIGN_P12
gh secret set LEDGE_SIGN_P12_PASSWORD < ~/Documents/Ledge-assinatura/ledge-assinatura-senha.txt
```

## Como funciona

- Um monitor global de mouse (sem permissão de Acessibilidade) percebe o botão descendo
  em outros apps; enquanto ele fica pressionado, o Ledge confere se o *pasteboard de
  arraste* do sistema mudou. Isso só acontece num arraste de verdade, com conteúdo.
- A prateleira é um `NSPanel` que não ativa o app, com SwiftUI e `glassEffect`.
- Arquivos são guardados como bookmarks e continuam funcionando depois de renomear ou mover.
- Dados sem arquivo (uma imagem do navegador, um arquivo prometido) vão para
  `~/Library/Application Support/Ledge/Inbox` e são apagados quando não são mais usados.
- A extensão de compartilhamento roda isolada (sandbox). Ela abre os arquivos compartilhados com o Ledge
  (como o *Abrir com*) e entrega links, textos e imagens por um pasteboard privado.
- As ações do Atalhos são App Intents. O `scripts/build.sh` pede ao compilador os valores constantes
  e roda o `appintentsmetadataprocessor` do Xcode, como faria um build no Xcode.

## Próximos passos

- Versões assinadas e notarizadas.

## Créditos

Inspirado na categoria de apps de prateleira do macOS. O Ledge é uma implementação
independente e original; as notas de pesquisa estão em [docs/research](docs/research/yoink-teardown.md).

## Licença

[MIT](LICENSE)
