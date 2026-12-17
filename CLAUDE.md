# CLAUDE.md

`nfcom` is a Ruby gem for issuing NF-COM (Nota Fiscal de Comunicação, model 62), the Brazilian telecom/ISP invoice, against SEFAZ SOAP webservices, plus DANFE-COM PDF rendering.

## Commands

```bash
bundle install
bundle exec rspec                      # or: rspec spec/path_spec.rb:LINE
bundle exec rubocop
bundle exec rake                       # spec + rubocop
bundle exec rake ci                    # spec + rubocop + bundler-audit (needs network)
bundle exec irb -r ./lib/nfcom
```

CI runs RSpec on Ruby 3.3 and 3.4, and RuboCop on 3.4. The minimum Ruby is 3.3.

## Language and style

- Domain names, comments, error messages, spec descriptions, README, CHANGELOG and commit messages are in Portuguese (some older commits are in English). Follow that.
- XML tag names (`ide`, `emit`, `dest`, `gFat`, `cStat`...) come from the SEFAZ schema and must not be renamed.
- Single quotes, `# frozen_string_literal: true`, 120 columns.
- Every `lib/` file is required explicitly in `lib/nfcom.rb`; there is no autoloading.

## Architecture

Emission, orchestrated by `Client#autorizar`:

1. `Models::Nota#valida?` (cascades to emitente, destinatario, itens, fatura)
2. `Nota#gerar_chave_acesso` (44-digit access key)
3. `Builder::XmlBuilder` then `Builder::Signature` (XMLDSig, RSA-SHA1 and C14N as SEFAZ requires)
4. `Webservices::Autorizacao`: `XmlCleaner`, gzip + base64, SOAP 1.2 envelope, mutual TLS
5. `Parsers::Autorizacao` returns a hash, or raises `NotaRejeitada` when `cStat != 100`
6. `Utils::XmlAuthorized` wraps the signed XML and protocol into `nfcomProc`, the legally valid document

Consulta, status and inutilização follow the same `Webservices::*` + `Parsers::*` pairing. Only the authorization request is compressed.

`Tributacao::SimplesNacional` decides, from `data_emissao`, whether a CRT 1 nota gets `ICMSSN` + `gTribSN` (from 2027-01-01; NT 2026.005). Rates and `cClassTrib` come from the caller, never hardcoded. `gIBSCBS` (regime regular) is not implemented. Official schemas used by the specs are in `spec/fixtures/schemas/`.

`Builder::DanfeCom` renders the PDF from an authorized XML string, not from model objects.

Validation lives in the models' `erros` methods, backed by `Validators::SchemaValidator` (regexes `erNN` and domains `dNN` from the official schema). There is no XSD validation at runtime: `Validators::XmlValidator` only checks well-formedness, and neither it nor `BusinessRules` is called by `Client`.

## Things that will surprise you

- `Nota` reads the global `Nfcom.configuration` (default série, UF in the access key), even when `Client.new` was given a different config.
- `cNF` is 7 digits in the XML but zero-padded to 8 inside the access key. This is intentional.
- Webservice URLs exist only for PE, in `Configuration`.
- `Client#inutilizar` cannot currently work: `Webservices::Inutilizacao` asks for the `:inutilizacao` URL, which `Configuration` doesn't define, so it raises `ConfigurationError`.
- `Client#autorizar` retries only on `SefazIndisponivel`, which nothing in `lib/` raises (`post_soap` raises `SefazError` / `TimeoutError`), so real outages are not retried.
- `post_soap` uses `OpenSSL::SSL::VERIFY_NONE`: the SEFAZ server certificate is not verified.

## Testing

- No real certificate or network is needed. Use the shared contexts `'com certificado mockado'` and `'com configuração padrão'` (`spec/support/shared_contexts.rb`). WebMock blocks real HTTP.
- `spec_helper` resets `Nfcom.configuration` before each example.

## Changes and releases

- Version is in `lib/nfcom/version.rb`; update `CHANGELOG.md` with it. Entries there run oldest first, under an empty `[Unreleased]` heading at the top.
- The gem packages `git ls-files`, so anything committed outside `spec/`, `bin/` and the Gemfile ships to users. Never commit certificates or XMLs with real customer data.
- Accepted advisories are listed in `.bundler-audit.yml`.
