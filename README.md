# ci-templates

Pipelines compartilhados da plataforma payin (ADRs 0024, 0027, 0029 e 0034), usados por versão:

```yaml
include:
  - project: payin/platform/ci-templates
    ref: v1.0.2
    file: /templates/kotlin-service.yml
```

| Template | Para quê |
|---|---|
| `kotlin-service.yml` | Serviço: verificação, imagem por Jib, versão, deploy em dev, smoke e MR de promoção para hml |
| `kotlin-library.yml` | Biblioteca: verificação e publicação no Package Registry |
| `spec-check.yml` | Só o processo SDD, o lint de Markdown e a busca de segredos |

- A versão do serviço sai dos Conventional Commits. O squash usa o título do MR, então é ele que conta.
- `sonar` liga com `SONAR_HOST_URL` e `SONAR_TOKEN`; `pact`, com `PACT_BROKER_BASE_URL` (F4).
- O projeto Gradle precisa das tarefas `ktlintCheck`, `detekt`, `test`, `integrationTest`, `cyclonedxBom` e `jib` ou
  `publish`. O plugin de convenções do `kotlin-commons` traz todas.

Mudou algo? Suba `VERSION` e `PAYIN_CI_REF` em `templates/base.yml` juntos; o merge na `main` cria a tag.
Testes: `bash tests/run.sh`.
