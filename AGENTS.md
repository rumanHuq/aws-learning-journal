# AGENTS.md

## Repo shape

- **Not a monorepo**: no workspaces, no root `package.json`. Three independent parts — `backend/`, `frontend/`, `infrastructure/`. Run every npm command *inside* its directory.
- `tutorials/aws-infra-curriculum.md` = project plan (phased AWS/DevOps curriculum). Read before large feature work; it defines direction.
- Root `README.md` = project idea/overview.

## Backend (Express 5 + TypeScript)

- Run: `npm run dev` → `node --watch --env-file=.env src/main.ts`. Node executes TS directly (type stripping) — **no build step**.
- **`backend/.env` must exist** or `dev` crashes (`--env-file` errors on missing file). Contains `PORT=9999` (app default is 3000). File is gitignored — recreate if missing.
- No lint/typecheck/format scripts despite deps installed. Use:
  - lint: `npx oxlint`
  - format: `npx oxfmt .`
  - typecheck: `npx tsc --noEmit` (tsconfig emits declarations — always pass `--noEmit`)
- tsconfig is stricter than defaults: `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`, `noPropertyAccessFromIndexSignature`, `verbatimModuleSyntax`. Casual code will fail typecheck.

## Frontend (Vite 8 + React 19)

- `npm run dev` — Vite dev server.
- `npm run build` = `tsc -b && vite build` — **typecheck only runs via build**; for typecheck alone: `npx tsc -b`.
- `npm run lint` — oxlint. Format: `npx oxfmt .`
- React Compiler enabled via babel preset in `vite.config.ts` — memoization is automatic; don't hand-memo or add `React.memo` reflexively.

## Verification order

- frontend: `npm run lint` → `npx tsc -b` → `npm run build`
- backend: `npx oxlint` → `npx tsc --noEmit`
- **No tests, no CI, no pre-commit hooks exist.** Don't hunt for them; don't invent test commands.

## Infrastructure (MiniStack + Terraform)

- Start emulator: `cd infrastructure && docker compose up -d`
  - MiniStack = local AWS emulator, `localhost:4566`, `AUTH=true`, dummy creds `test`/`test`, account `000000000000`
  - StackPort UI = `127.0.0.1:8888`
- Terraform root: `infrastructure/terraform/`.
  - `var.is_local=true` points all AWS provider endpoints at `localhost:4566`; **default is `false` (real AWS)**.
  - `region` has **no default** — always pass a var file:
    - local: `terraform plan -var-file=dev.tfvars` (sets `is_local=true`, `us-east-1`)
    - prod: `-var-file=prod.tfvars` (`us-north-1`, real AWS)
  - `*.tfvars` and `*.tfstate` are gitignored but exist locally — do not delete or commit them.
- Reset local env — `infrastructure/reset-infra.md` has **typos** (`distroy`, `approve--auto-approve`); correct form:
  ```sh
  curl -X POST http://localhost:4566/_ministack/reset
  terraform destroy --auto-approve -var-file=dev.tfvars
  terraform apply --auto-approve -var-file=dev.tfvars
  ```
- Emulator caveats (IAM lax unless `AUTH=true`, no real DNS/KMS/VPC) are catalogued in `tutorials/aws-infra-curriculum.md` — trust that over guessing emulator behavior.
