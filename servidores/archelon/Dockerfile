# Imagem do archelon da bancada (tickets #19/#49): o
# molde do Containerfile oficial da release — a base
# distroless pinada por digest e o binário oficial da
# release, baixado e conferido por sha256 pelo
# provisionamento (bin/archelon, fora do git). NENHUM
# build da fonte: o SUT sob teste é o artefato que o
# projeto entrega, não um que a bancada produziu
# (docs/archelon.md, decisões recusadas).
FROM gcr.io/distroless/static-debian12:nonroot@sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab
COPY bin/archelon /usr/local/bin/archelon
ENV ARCHELON_CONFIG=/data/archelon.toml
ENV ARCHELON_SERVER__BIND=0.0.0.0:3000
WORKDIR /data
EXPOSE 3000
ENTRYPOINT ["/usr/local/bin/archelon"]
CMD ["serve"]
