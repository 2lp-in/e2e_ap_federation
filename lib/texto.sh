# texto.sh — a régua de comparação de conteúdo do
# instrumento (SPEC-001, seção «Identidades e corpus»):
# IDs e timestamps normalizam, o resto compara exato — e o
# texto que a API de um software devolve nunca é o texto
# que foi publicado (vem como HTML renderizado). Quem
# compara — driver, provisionamento, runner — usa esta
# função única, pra régua não divergir entre as peças.
#
# normaliza_texto: lê da stdin e imprime o texto
# comparável — sem tags, entidades desescapadas, menção
# sem domínio (a renderização HTML das APIs apresenta
# menção remota como @usuária; o objeto ActivityPub
# carrega a menção inteira, e a comparação é sobre o
# texto publicado), espaços colapsados.

normaliza_texto() {
  sed -e 's/<[^>]*>//g' \
    -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' \
    -e "s/&#39;/'/g" -e "s/&apos;/'/g" -e 's/&amp;/\&/g' \
    | sed -E 's/@([A-Za-z0-9_]+)@[A-Za-z0-9.-]+/@\1/g' \
    | tr '\n\t' '  ' \
    | sed -e 's/  */ /g' -e 's/^ //' -e 's/ $//'
}
