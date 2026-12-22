FROM hexpm/elixir:1.18.4-erlang-27.3.4.1-debian-bookworm-20250630-slim AS build

ENV MIX_ENV=prod LANG=C.UTF-8
WORKDIR /app
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential git ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && mix local.hex --force \
 && mix local.rebar --force

COPY mix.exs mix.lock ./
COPY config/config.exs config/
RUN mix deps.get --only prod --check-locked && mix deps.compile

COPY lib lib
COPY priv priv
COPY config/runtime.exs config/
COPY rel rel
RUN mix assets && mix release

FROM debian:bookworm-20250630-slim

ENV LANG=C.UTF-8 PORT=5000
RUN apt-get update \
 && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 ca-certificates \
    libjpeg-turbo-progs imagemagick-6.q16 tesseract-ocr tesseract-ocr-ita tesseract-ocr-eng zbar-tools util-linux \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build --chown=nobody:nogroup /app/_build/prod/rel/dispensa/ ./
COPY Procfile app.json ./
USER nobody
EXPOSE 5000
CMD ["/app/bin/server"]
