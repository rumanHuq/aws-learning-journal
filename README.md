# aws-journal

Personal learning journal for AWS infrastructure & DevOps — local-first, no real AWS bill.

**The idea:** practice real AWS skills on an emulator. A Dockerized [MiniStack](https://ministack.org) (LocalStack-like, endpoint `localhost:4566`) provides S3, DynamoDB, SQS, Lambda, IAM, etc. Terraform provisions it, an Express backend and React frontend consume it — all runnable on a laptop.

Follows the phased interview curriculum in [`tutorials/aws-infra-curriculum.md`](tutorials/aws-infra-curriculum.md) (Terraform fundamentals → S3 → IAM → DynamoDB → SQS/SNS → Lambda → API Gateway → …), one module at a time.

## Layout

| Directory | What |
|---|---|
| `backend/` | Express 5 + TypeScript, runs TS directly via Node (`npm run dev`) |
| `frontend/` | Vite + React 19 + React Compiler |
| `infrastructure/` | docker-compose (MiniStack) + Terraform root |
| `tutorials/` | The curriculum / study plan |

See [`AGENTS.md`](AGENTS.md) for exact dev commands and gotchas.
