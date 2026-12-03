# AWS Infrastructure / DevOps Interview Curriculum

### Local-first: MiniStack emulator + Terraform + Express.js + AWS SDK v3

> **Sources & honesty notes**
>
> - MiniStack facts sourced from official docs (ministack.org, v1.5.46, catalog + known-limitations + IaC + configuration pages). Re-verify against https://ministack.org/docs/ if the version has moved on.
> - **Assumed versions — verify yourself before installing, do not trust these blindly:**
>   - Terraform `>= 1.6` (needed for `terraform test`), `required_providers` `hashicorp/aws` `~> 6.0` (MiniStack docs state AWS provider **v5 and v6 compatible**; check https://registry.terraform.io/providers/hashicorp/aws for the current version).
>   - Node.js 20+ LTS, ESM (`"type": "module"`).
>   - AWS SDK v3: install latest `@aws-sdk/client-*` from npm (never `aws-sdk` v2).
> - Where I am unsure of an exact argument or API name, I say so inline. Check `terraform providers schema -json` / npm READMEs instead of guessing.
> - "Emulator caveat" = behavior differs from real AWS. Each says what to say in an interview instead.

---

## MiniStack supported services (authoritative planning list)

60+ services on one endpoint (`http://localhost:4566`). Plan only around these for code.

| Group                  | Services (plan around)                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Core**               | S3 (104 ops: buckets, versioning, lifecycle, notification → SQS/SNS/Lambda/EventBridge, presign-capable, replication), DynamoDB (query/scan, TTL, transactions, PartiQL, streams), SQS, SNS (fan-out to SQS/Lambda), Lambda (real execution incl. **Node.js on host**, layers, versions, ESMs, Function URLs), IAM (stored; **enforcement only with `AUTH=true`**), STS (AssumeRole), Secrets Manager, SSM Parameter Store, CloudFormation engine (161 resource types) |
| **Events**             | EventBridge (buses/rules/targets/archives), EventBridge Scheduler, Pipes (**only DynamoDB Streams → SNS delivers**), Step Functions (state machines, sync exec, `SFN_MOCK_CONFIG`), IoT                                                                                                                                                                                                                                                                                |
| **Observability**      | CloudWatch (metrics, alarms — **SNS alarm actions fire on state transition**), CloudWatch Logs (groups/streams/filter), CloudTrail (`CLOUDTRAIL_RECORDING=1`)                                                                                                                                                                                                                                                                                                          |
| **API/edge**           | API Gateway v1 (REST) + v2 (HTTP/WS, proxy integrations), AppSync (best-effort)                                                                                                                                                                                                                                                                                                                                                                                        |
| **Security**           | KMS (keys, encrypt/decrypt, grants), ACM (auto-ISSUED), WAFv2 (stored, mostly not enforced), Cognito (user pools, JWKS, OAuth)                                                                                                                                                                                                                                                                                                                                         |
| **Data/analytics**     | Kinesis, Firehose (S3 dest only), Athena (DuckDB on full image), Glue, OpenSearch (metadata; opt-in real container)                                                                                                                                                                                                                                                                                                                                                    |
| **Compute/containers** | EC2 (**metadata-only** unless `RegisterImage` opt-in), ECS (real Docker), EKS (k3s sidecar), Batch, AutoScaling (policies **never triggered**), ALB/ELBv2 (data-plane routing works)                                                                                                                                                                                                                                                                                   |
| **Databases**          | RDS (real Postgres/MySQL via Docker), ElastiCache (real Redis via Docker), DocumentDB, Aurora DSQL (metadata by default)                                                                                                                                                                                                                                                                                                                                               |
| **Other**              | SES (memory unless `SMTP_HOST`), EFS/Transfer (metadata), Route53 (zones/records — **no real DNS**), CloudFront (no caching), Organizations, AppConfig, CodeBuild, Backup, S3 Tables                                                                                                                                                                                                                                                                                   |

**Cross-cutting known limitations (from `/docs/limitations`):**

- **IAM lax by default**: `AUTH=false` → any credentials pass. `AUTH=true` enforces policy evaluation + SigV4 for IAM-user/STS-session keys; root keys (`test`, 12-digit) still bypass.
- **Stored-but-not-dispatched**: CloudWatch alarm → _Lambda_ target (SNS targets DO fire); API Gateway access logs written to config but not emitted; Step Functions `loggingConfiguration` stored, not written; AutoScaling policy triggers never fire; EventBridge API-Destination retries not modeled; ECS `awslogs` not written.
- **Metrics gaps**: Lambda `ConcurrentExecutions` missing; SQS `ApproximateNumberOfMessagesVisible` / `ApproximateAgeOfOldestMessage` **not tracked**.
- **Structurally impossible locally**: real VPC packet routing, real DNS propagation, real KMS-backed S3 SSE (SSE headers echoed, bytes stored as sent).
- **Misc**: lenient validation of optional fields; default account `000000000000`; state region-isolated except Aurora DSQL.

---

## Cross-cutting: repo layout & git conventions

**Layout (folder structure only):**

```
aws-infra-lab/
├── README.md
├── .env.example              # emulator vars only; never real secrets
├── infra/                    # Terraform root(s)
│   ├── versions.tf  provider.tf  main.tf  variables.tf  outputs.tf
│   ├── modules/              # created in P9-M1
│   └── envs/                 # dev.tfvars etc. (workspaces in P9-M1)
├── app/                      # Express + SDK v3 (ESM)
│   ├── package.json
│   ├── src/
│   │   ├── config/aws.js     # shared client singletons (P0-M3)
│   │   ├── config/app.js     # values from Terraform outputs → .env
│   │   ├── routes/
│   │   ├── services/         # one file per AWS service
│   │   └── lib/              # idempotency, error middleware
│   └── test/                 # unit + integration (hit MiniStack)
├── scripts/                  # awslocal wrapper, seed, smoke-test
├── .github/workflows/        # P10
└── tutorials/                # these docs
```

**Branching/tagging:** trunk-based. One branch per module: `module/p3-m1-ddb-basics` → PR/merge to `main` → **tag immediately**: `p3-m1-ddb-basics`. Tags are the progress record (nothing was in Git before). Every module's "Git checkpoint" field is mandatory.

---

# PHASE 0 — Foundations

## P0-M1 — Repo, Git hygiene, MiniStack, CLI endpoint wiring

- **Prereqs:** none.
- **Services/TF concepts:** none (infra: Docker run of MiniStack, AWS CLI endpoint flags).
- **Express goal:** n/a — establishes env contract every later module reuses.
- **Build deliverable:** `git init` repo with `.gitignore` (state files, `.env`, `*.tfstate*`, `node_modules`), `.env.example`, `docker-compose.yml` running `ministackorg/ministack:latest` on `4566` with a healthcheck against `http://localhost:4566/_ministack/health`, and a working `aws` CLI pointed at it.

### CODE REFERENCE CARD

**a) AWS SDK v3:** none this module (installed P0-M3).

**b) AWS CLI (this module's core):**

```bash
# health / readiness (MiniStack admin API)
curl -s http://localhost:4566/_ministack/health | head
# per-call endpoint flag — the pattern you'll type in every module
aws --endpoint-url http://localhost:4566 s3 ls
aws --endpoint-url http://localhost:4566 sts get-caller-identity
# env-var approach (honored by AWS CLI v2 + SDK v3): export once, drop the flag
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test \
       AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
aws s3api list-buckets
# clean slate between exercises
curl -X POST http://localhost:4566/_ministack/reset
```

- `s3 ls` → verifies endpoint routing; `sts get-caller-identity` → verifies creds path (returns default account `000000000000`).

**c) Terraform:** none this module. (Provider config = P0-M2.)

**d) Standard practice:**

- One env file contract: `AWS_ENDPOINT_URL` set = emulator, unset = real AWS. Never branch code on service names.
- `awslocal`: MiniStack docs don't ship one — write `scripts/awslocal` as `exec aws --endpoint-url "${AWS_ENDPOINT_URL:-http://localhost:4566}" "$@"`. (LocalStack's awslocal is the same idea; verify if your MiniStack version documents one.)
- Never commit `.env` or `*.tfstate*`.
- Prefer CLI `--endpoint-url` in docs/snippets so readers see exactly where traffic goes.

**Emulator caveat:** default account `000000000000`; any creds work unless `AUTH=true`. _Interview:_ explain real AWS SigV4 signing, why emulators skip it by default, and what `AUTH=true` changes.

**Interview talking points:** (1) How does an SDK decide region/endpoint/creds? → default provider chain: env → shared profile → IMDS/SSO; explain endpoint resolution. (2) Why path-style vs virtual-hosted S3 URLs? (3) What's in a shared credentials file vs a profile in `~/.aws/config`?

**Git checkpoint:** `git commit -m "P0-M1: repo skeleton, dockerized MiniStack, CLI endpoint wiring" && git tag p0-m1-foundations`

---

## P0-M2 — Terraform fundamentals: provider, state, variables, outputs

- **Prereqs:** P0-M1.
- **Services/TF concepts:** `terraform` block, `provider "aws"` (MiniStack endpoints), `variable`/`locals`/`output`, local state, `terraform.tfvars`, state as sensitive artifact.
- **Express goal:** Terraform `output` values are the _only_ source of resource identifiers for the app (bucket name in P1, etc.) — exported to `.env` via a tiny script.
- **Build deliverable:** `infra/` that creates the first S3 bucket + writes `outputs` → `../app/.env` (a `scripts/sync-outputs.sh` using `terraform output -raw`).

### CODE REFERENCE CARD

**a) AWS SDK v3:** none.

**b) AWS CLI:**

```bash
aws --endpoint-url http://localhost:4566 s3api list-buckets --query 'Buckets[].Name'
aws --endpoint-url http://localhost:4566 s3api get-bucket-versioning --bucket <name>
terraform -chdir=infra state list        # verify resource registration
terraform -chdir=infra output -raw bucket_name
```

**c) Terraform:**

```hcl
# versions.tf
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" } # VERIFY on registry.terraform.io
  }
}
# provider.tf — pattern verified against ministack.org/docs/iac (v5 & v6 compatible)
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  s3_use_path_style           = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  endpoints { s3 = "http://localhost:4566" } # add one line per service as modules need them
}
variable "bucket_name" { type = string }
resource "aws_s3_bucket" "lab" { bucket = var.bucket_name }
output "bucket_name" { value = aws_s3_bucket.lab.bucket }
```

- Older tutorials get wrong: pre-v4 monolithic `aws_s3_bucket` with inline `acl`/`versioning`/`lifecycle_rule` — those moved to split resources (`aws_s3_bucket_versioning`, `aws_s3_bucket_lifecycle_configuration`, `aws_s3_bucket_policy`, …). Also `provider` `endpoints` block vs old per-service `endpoint` attrs.

**d) Standard practice:** one root per environment; `terraform fmt` before every commit; never commit state; outputs feed app config (never hardcode ARNs/names in Express).

**Emulator caveat:** bucket names global; wrong-region signing → `301 PermanentRedirect` (same as real AWS — good interview fodder on global S3 namespace).

**Interview talking points:** (1) What's in state and why is it sensitive? (2) local vs remote state trade-offs. (3) What breaks when two engineers run apply against local state?

**Git checkpoint:** `"P0-M2: terraform root, MiniStack provider endpoints, outputs→env"`, tag `p0-m2-terraform-basics`

---

## P0-M3 — Express skeleton + AWS SDK v3 shared client module

- **Prereqs:** P0-M1, P0-M2.
- **Services/TF concepts:** none new; consumes P0-M2 outputs.
- **Express goal:** single shared `awsConfig` + **one client instance per service, created once at module load, reused everywhere**; uniform error middleware mapping SDK errors to HTTP.
- **Build deliverable:** Express app with `/health` (verifies MiniStack reachability via `STS GetCallerIdentity`), `config/aws.js` singleton pattern, error middleware, `.env` populated from Terraform outputs.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-sts          # later: client-s3, client-dynamodb, client-sqs, ...
```

```js
// app/src/config/aws.js — THE shared config; import clients from here, never `new` in handlers
import { STSClient, GetCallerIdentityCommand } from "@aws-sdk/client-sts";

const isEmulator = Boolean(process.env.AWS_ENDPOINT_URL);

export const awsConfig = {
  region: process.env.AWS_REGION ?? "us-east-1",
  endpoint: process.env.AWS_ENDPOINT_URL || undefined, // undefined → real AWS default endpoints
  credentials: isEmulator ? { accessKeyId: "test", secretAccessKey: "test" } : undefined, // real AWS: default provider chain (env → profile → IMDS)
};

export const sts = new STSClient(awsConfig); // created ONCE, reused for process lifetime

export async function whoAmI() {
  try {
    const { Account, Arn } = await sts.send(new GetCallerIdentityCommand({}));
    return { Account, Arn };
  } catch (err) {
    console.error("sts failed:", err.name, err.$metadata?.httpStatusCode);
    throw err; // error middleware (Express) maps err.name → status
  }
}
```

**b) AWS CLI:**

```bash
aws sts get-caller-identity                       # sanity before app starts
aws configure export-to-credentials --profile x   # (optional) inspect profile chain
curl -s localhost:3000/health                     # app-side verification
```

**c) Terraform:** none new (outputs already flow in `.env`).

**d) Standard practice:**

- Clients are expensive: construct once at module scope; share across requests.
- Never hardcode region/credentials — env only; `AWS_ENDPOINT_URL` presence = mode switch.
- Map SDK errors centrally: `err.name` (`NoSuchKey`, `AccessDeniedException`) + `err.$metadata.httpStatusCode`; don't parse messages.
- Log `err.$metadata.requestId` — matches real-AWS support/debug workflow.

**Emulator caveat:** no SigV4 validation unless `AUTH=true`; any creds pass. _Interview:_ describe SigV4 canonical request, why SDKs sign by default, what clock skew does.

**Interview talking points:** (1) Default credential chain order? (2) Why modular v2→v3 SDK (tree-shaking, one client per service)? (3) Retry strategy: default `maxAttempts`, adaptive mode, backoff — and what a throttling error (`429`/`ThrottlingException`) means.

**Git checkpoint:** `"P0-M3: express + sdk v3 shared client config, error middleware"`, tag `p0-m3-express-sdk`

---

# PHASE 1 — S3

> S3 **events** moved to P4-M2 (needs SQS first — chronology constraint).

## P1-M1 — Buckets, objects, policies, versioning, presigned URLs

- **Prereqs:** P0-M1…P0-M3.
- **Services/TF concepts:** S3 buckets/objects, bucket policy, versioning; `aws_s3_bucket` + split resources (`_versioning`, `_policy`, `_server_side_encryption_configuration`), `aws_s3_object`, data `aws_s3_bucket`.
- **Express goal:** upload endpoint stores object + returns **presigned PUT URL** (client uploads directly); download endpoint streams `GetObject`; listing via Express.
- **Build deliverable:** Express routes `POST /uploads` (presign), `GET /files/:key`, `GET /files` + Terraform-managed bucket with versioning and a TLS-only bucket policy.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-s3 @aws-sdk/s3-request-presigner
```

```js
import {
  S3Client,
  PutObjectCommand,
  GetObjectCommand,
  ListObjectsV2Command,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { s3 } from "../config/aws.js"; // singleton from P0-M3 + forcePathStyle when emulating

export async function presignPut(Bucket, Key, contentType) {
  return getSignedUrl(s3, new PutObjectCommand({ Bucket, Key, ContentType: contentType }), {
    expiresIn: 300,
  });
}
export async function getText(Bucket, Key) {
  try {
    const { Body, VersionId } = await s3.send(new GetObjectCommand({ Bucket, Key }));
    return { text: await Body.text(), VersionId };
  } catch (err) {
    if (err.name === "NoSuchKey") return null;
    throw err;
  }
}
```

**b) AWS CLI:**

```bash
aws s3api put-object --bucket $B --key a.txt --body ./a.txt      # write
aws s3api get-object --bucket $B --key a.txt out.txt             # read (verify bytes round-trip)
aws s3api list-object-versions --bucket $B                       # verify versioning ON
aws s3api get-bucket-policy --bucket $B                          # verify TLS-only policy stored
aws s3 presign put-object --bucket $B --key b.txt --expires-in 300 # presign from CLI
# (prefix all with --endpoint-url http://localhost:4566 unless AWS_ENDPOINT_URL is exported)
```

**c) Terraform:**

```hcl
resource "aws_s3_bucket" "lab" { bucket = var.bucket_name }
resource "aws_s3_bucket_versioning" "lab" {
  bucket = aws_s3_bucket.lab.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_policy" "tls_only" {
  bucket = aws_s3_bucket.lab.id
  policy = data.aws_iam_policy_document.tls_only.json # aws_iam_policy_document data source
}
resource "aws_s3_object" "seed" {
  bucket = aws_s3_bucket.lab.id
  key    = "seed/hello.txt"
  source = "${path.module}/seed/hello.txt"
  etag   = filemd5("${path.module}/seed/hello.txt")
}
```

- Note: `etag` for non-multipart uploads; SSE-KMS changes etag semantics (use `source_hash` instead — verify for your provider version).

**d) Standard practice:** least-privilege bucket policy (`aws:SecureTransport`, `Principal: "*"` only for deny statements); presigned URLs short-lived; use `HeadObject` for existence checks; never put user input in unencoded keys without sanitizing.

**Emulator caveat:** SSE-KMS headers validated/stored, **no real cryptography**; replication delivers (works). _Interview:_ explain SSE-S3 vs SSE-KMS vs SSE-C, and why KMS adds $/request + key policy complexity.

**Interview talking points:** (1) Presigned URL expiry/signature internals? (2) When bucket policy vs IAM policy vs ACL? (3) S3 consistency model (strong since 2020)? (4) Versioning + MFA delete.

**Git checkpoint:** `"P1-M1: s3 bucket, versioning, policy, presigned urls"`, tag `p1-m1-s3-basics`

---

## P1-M2 — Lifecycle configuration, CORS, SSE headers

- **Prereqs:** P1-M1.
- **Services/TF concepts:** `aws_s3_bucket_lifecycle_configuration` (rules, `filter`, transitions/expiration, noncurrent version expiration), `aws_s3_bucket_cors_configuration`, `aws_s3_bucket_server_side_encryption_configuration`.
- **Express goal:** browser-friendly upload (CORS preflight from Express docs); app tags objects so lifecycle rules scope by prefix/tag.
- **Build deliverable:** bucket with lifecycle rule (expire noncurrent versions, transition current to STANDARD_IA **as config only**) + CORS allowing the Express origin + default SSE.

### CODE REFERENCE CARD

**a) AWS SDK v3:** config ops on same client:

```js
import { PutBucketLifecycleConfigurationCommand, PutBucketCorsCommand } from "@aws-sdk/client-s3";
await s3.send(
  new PutBucketLifecycleConfigurationCommand({
    Bucket,
    LifecycleConfiguration: {
      Rules: [
        {
          ID: "expire-noncurrent",
          Status: "Enabled",
          Filter: { Prefix: "uploads/" }, // rule: empty Filter {} = whole bucket
          NoncurrentVersionExpiration: { NoncurrentDays: 30 },
          Expiration: { Days: 90 },
        },
      ],
    },
  }),
);
```

**b) AWS CLI:**

```bash
aws s3api get-bucket-lifecycle-configuration --bucket $B   # verify stored config
aws s3api get-bucket-cors --bucket $B
aws s3api put-object --bucket $B --key uploads/x.txt --body f.txt
aws s3api list-object-versions --bucket $B                 # later: confirm noncurrent cleanup (emulator ages fast? verify)
```

**c) Terraform:**

```hcl
resource "aws_s3_bucket_lifecycle_configuration" "lab" {
  bucket = aws_s3_bucket.lab.id
  rule {
    id     = "expire-uploads"
    status = "Enabled"
    filter { prefix = "uploads/" }           # required in modern provider (empty {} = all)
    expiration { days = 90 }
    noncurrent_version_expiration { noncurrent_days = 30 }
  }
}
resource "aws_s3_bucket_cors_configuration" "lab" {
  bucket = aws_s3_bucket.lab.id
  cors_rule {
    allowed_methods = ["PUT", "GET"]
    allowed_origins = [var.app_origin]
    allowed_headers = ["*"]
    max_age_seconds = 3000
  }
}
```

- Older tutorials get wrong: `filter` omitted (v4+ requires it, even `{}`); inline `lifecycle_rule` on `aws_s3_bucket` gone since v4.

**d) Standard practice:** lifecycle before it's needed (cost conversation); tag/prefix scope rules; CORS = browser-only control, **never a security boundary** (server still signs requests).

**Emulator caveat:** transition to storage classes is config-only locally; Glacier objects unreadable until restore (seconds, not hours). _Interview:_ real transition timings, retrieval costs, why S3 storage-class tiering is out of scope for hands-on (it's theory-only — see theory track).

**Interview talking points:** (1) Lifecycle rule evaluation order/priorities? (2) Abort incomplete multipart uploads — why it matters for cost? (3) CORS preflight vs actual request?

**Git checkpoint:** `"P1-M2: s3 lifecycle, cors, default encryption config"`, tag `p1-m2-s3-lifecycle`

---

# PHASE 2 — IAM

## P2-M1 — Users, policies, access keys; least-privilege for the app

- **Prereqs:** P1-M2.
- **Services/TF concepts:** IAM users, customer-managed policies, inline vs attached policies, policy documents; `aws_iam_user`, `aws_iam_policy`, `aws_iam_user_policy_attachment`, data `aws_iam_policy_document`, `aws_iam_access_key`.
- **Express goal:** app runs as a dedicated IAM user (access key from env/Secrets in P7) scoped to exactly one bucket + one table — demonstrating least privilege.
- **Build deliverable:** Terraform creates `lab-app-user` with a policy allowing `s3:GetObject/PutObject` on the lab bucket only; Express configured with those keys makes a call that would be denied with a wider-denied action.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-iam
```

```js
import {
  IAMClient,
  CreateUserCommand,
  PutUserPolicyCommand,
  CreateAccessKeyCommand,
} from "@aws-sdk/client-iam";
const iam = new IAMClient(awsConfig);
await iam.send(new CreateUserCommand({ UserName: "lab-app" }));
await iam.send(
  new PutUserPolicyCommand({
    UserName: "lab-app",
    PolicyName: "s3-scoped",
    PolicyDocument: JSON.stringify({
      Version: "2012-10-17",
      Statement: [
        {
          Effect: "Allow",
          Action: ["s3:GetObject", "s3:PutObject"],
          Resource: `arn:aws:s3:::${bucket}/*`,
        },
      ],
    }),
  }),
);
```

(Prefer Terraform for policy authorship; SDK shown for interview fluency.)

**b) AWS CLI:**

```bash
aws iam list-users
aws iam list-user-policies --user-name lab-app
aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::000000000000:user/lab-app \
  --action-names s3:GetObject --resource-arn arn:aws:s3:::lab-bucket/*   # access analyzer in CLI form
aws iam create-access-key --user-name lab-app
```

**c) Terraform:**

```hcl
data "aws_iam_policy_document" "app_s3" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.lab.arn}/*"]
  }
}
resource "aws_iam_policy" "app_s3" { name = "lab-app-s3" policy = data.aws_iam_policy_document.app_s3.json }
resource "aws_iam_user" "app" { name = "lab-app" }
resource "aws_iam_user_policy_attachment" "app_s3" {
  user = aws_iam_user.app.name
  policy_arn = aws_iam_policy.app_s3.arn
}
```

**d) Standard practice:** policies in `aws_iam_policy_document` (no hand-written JSON); least privilege + explicit deny for `iam:*`/`s3:DeleteBucket`; no long-lived keys in code — rotation story comes in P7; **never hardcode ARNs** (use `${resource.arn}` interpolations).

**Emulator caveat:** **`AUTH=false` by default → every call succeeds regardless of policy.** To see denials: run MiniStack with `AUTH=true` and use IAM-user keys (root key `test` still bypasses; `MINISTACK_AUTOCREATE_AWS_MANAGED=1` if you attach uncommon AWS-managed policies). _Interview:_ say "on real AWS, IAM evaluation is deny-by-default, explicit-deny-wins, SCPs → resource policies → identity policies order; here I verify intent with `simulate-principal-policy`."

**Interview talking points:** (1) Identity vs resource-based policy evaluation? (2) When inline vs attached managed policy? (3) What does `aws:PrincipalArn`/condition keys buy you? (4) How would you audit key age?

**Git checkpoint:** `"P2-M1: iam user + least-privilege policy via policy document"`, tag `p2-m1-iam-users`

---

## P2-M2 — Roles, assume-role (STS), temporary credentials

- **Prereqs:** P2-M1.
- **Services/TF concepts:** IAM roles, trust policy (`sts:AssumeRole`), session policies; `aws_iam_role`, `aws_iam_role_policy`, data `aws_iam_policy_document` with `principals`/`actions`.
- **Express goal:** app calls `STS AssumeRole` to obtain **short-lived creds** for a service-scoped role, caches them until expiry, and uses them for S3 calls — the standard pattern (never ship long-lived keys for cross-service access).
- **Build deliverable:** Terraform creates `lab-task-role` with trust on the app user; Express `POST /login-aws` assumes it and proves a scoped call works while a disallowed call fails (with `AUTH=true`).

### CODE REFERENCE CARD

**a) AWS SDK v3:** uses `@aws-sdk/client-sts` (installed P0-M3) + `@aws-sdk/credential-providers` optional.

```js
import { AssumeRoleCommand } from "@aws-sdk/client-sts";
import { S3Client, ListObjectsV2Command } from "@aws-sdk/client-s3";

export async function scopedClient(roleArn) {
  const { Credentials } = await sts.send(
    new AssumeRoleCommand({
      RoleArn: roleArn,
      RoleSessionName: "express-lab",
      DurationSeconds: 900,
    }),
  );
  return new S3Client({
    ...awsConfig,
    credentials: {
      accessKeyId: Credentials.AccessKeyId,
      secretAccessKey: Credentials.SecretAccessKey,
      sessionToken: Credentials.SessionToken,
    },
  });
}
// cache until Credentials.Expiration - 60s; refresh on 401/expiry
```

**b) AWS CLI:**

```bash
aws sts assume-role --role-arn arn:aws:iam::000000000000:role/lab-task-role \
  --role-session-name cli --duration-seconds 900
# export the 3 returned values as AWS_ACCESS_KEY_ID/SECRET/TOKEN, then:
aws s3 ls    # now acting as the role
aws sts get-caller-identity    # Arn should show assumed-role session
```

**c) Terraform:**

```hcl
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals { type = "AWS" identifiers = [aws_iam_user.app.arn] }
  }
}
resource "aws_iam_role" "task" {
  name               = "lab-task-role"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}
resource "aws_iam_role_policy" "task_s3" {
  name = "s3-scoped" role = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.app_s3.json   # reuse P2-M1 document
}
```

**d) Standard practice:** roles not users for anything that runs; session names always set (audit trail); duration ≤ 1h for humans, ≤ hours with rotation; cache creds but re-assume before `Expiration`.

**Emulator caveat:** STS AssumeRole round-trips, but signature/session validation only under `AUTH=true` (and root key bypasses). _Interview:_ explain real session-token flow, `AWS_ROLE_SESSION_NAME` in ECS/Lambda, and web-identity/OIDC roles.

**Interview talking points:** (1) Trust policy vs permissions policy? (2) What breaks when a role trusts a deleted user? (3) Cross-account role design + external ID (confused deputy)? (4) Why `AssumeRoleWithWebIdentity` for browsers?

**Git checkpoint:** `"P2-M2: sts assume-role pattern with cached temp creds"`, tag `p2-m2-iam-roles`

---

# PHASE 3 — DynamoDB

## P3-M1 — Keys, GSI/LSI, access patterns, single-table reads

- **Prereqs:** P2-M2.
- **Services/TF concepts:** DynamoDB tables, partition/sort keys, GSI/LSI, capacity modes; `aws_dynamodb_table` with `hash_key`/`range_key`, `attribute` (S/N/B), `global_secondary_index`/`local_secondary_index`, `billing_mode`, `projection_type`.
- **Express goal:** `DocumentClient` CRUD implementing 2-3 named access patterns (e.g. `getOrderById`, `listOrdersByStatus` via GSI, `listRecentOrdersByCustomer` via sort key) — Query only, no Scan in app code.
- **Build deliverable:** single table `orders` (PK `pk`, SK `sk`, GSI1 on `gsi1pk/gsi1sk`) + Express routes demonstrating each access pattern with the right command.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-dynamodb @aws-sdk/lib-dynamodb
```

```js
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import {
  DynamoDBDocumentClient,
  PutCommand,
  QueryCommand,
  GetCommand,
} from "@aws-sdk/lib-dynamodb";

export const ddb = DynamoDBDocumentClient.from(
  new DynamoDBClient(awsConfig),
  { marshallOptions: { removeUndefinedValues: true } }, // never send JS undefined
);

export async function putOrder(order) {
  await ddb.send(
    new PutCommand({
      TableName: process.env.TABLE_NAME,
      Item: {
        pk: `ORDER#${order.id}`,
        sk: "META",
        gsi1pk: `STATUS#${order.status}`,
        gsi1sk: order.createdAt,
        ...order,
      },
      ConditionExpression: "attribute_not_exists(pk)", // idempotent create
    }),
  );
}
export async function listByStatus(status) {
  const { Items } = await ddb.send(
    new QueryCommand({
      TableName: process.env.TABLE_NAME,
      IndexName: "gsi1",
      KeyConditionExpression: "gsi1pk = :p",
      ExpressionAttributeValues: { ":p": `STATUS#${status}` },
    }),
  );
  return Items;
}
```

**b) AWS CLI:**

```bash
aws dynamodb list-tables
aws dynamodb describe-table --table-name orders      # verify GSI definitions + STREAM status
aws dynamodb query --table-name orders --index-name gsi1 \
  --key-condition-expression "gsi1pk = :p" --expression-attribute-values '{":p":{"S":"STATUS#new"}}'
aws dynamodb scan --table-name orders --max-results 5  # for inspection only — not an access pattern
```

**c) Terraform:**

```hcl
resource "aws_dynamodb_table" "orders" {
  name         = "orders"
  billing_mode = "PAY_PER_REQUEST"          # on-demand; provisioned needs read/write_capacity
  hash_key     = "pk"
  range_key    = "sk"
  attribute { name = "pk", type = "S" }
  attribute { name = "sk", type = "S" }
  attribute { name = "gsi1pk", type = "S" }
  attribute { name = "gsi1sk", type = "S" }
  global_secondary_index {
    name            = "gsi1"
    hash_key        = "gsi1pk"
    range_key       = "gsi1sk"
    projection_type = "ALL"                  # KEY_LIST / INCLUDE cheaper, less flexible
  }
}
```

- Note: LSI must be declared at table creation (can't add later); GSI hot-partition risk is the classic interview answer.

**d) Standard practice:** design **access patterns first**, keys second; Query never Scan in request path; `ConditionExpression` for idempotency; single-table design over table-per-entity when patterns share partitions; paginate with `ExclusiveStartKey`.

**Emulator caveat:** no DynamoDB capacity-throttling behavior to observe locally; on-demand mode hides hot-key reality. _Interview:_ explain WCU/RCU math, eventual vs consistent reads, adaptive capacity, and what on-demand costs at steady load.

**Interview talking points:** (1) Why sort keys + `begins_with` for one-to-many? (2) GSI vs LSI (when each)? (3) What happens when a GSI goes `DEPLOYING`? (4) When would you pick RDS over DynamoDB?

**Git checkpoint:** `"P3-M1: dynamodb table + gsi access patterns in express"`, tag `p3-m1-dynamodb-keys`

---

## P3-M2 — TTL, streams, change-data capture reads

- **Prereqs:** P3-M1.
- **Services/TF concepts:** TTL (`ttl` block), streams (`stream_enabled`/`stream_view_type`), stream ARN output; data source `aws_dynamodb_table`.
- **Express goal:** Express worker endpoint that polls the stream (`GetShardIterator` → `GetRecords`) and applies changes (e.g. maintains a read-model), plus TTL-flagged sessions expiring.
- **Build deliverable:** table with TTL on `expiresAt` + stream `NEW_AND_OLD_IMAGES`; a `scripts/stream-pump.mjs` (or Express route) that consumes records and logs/updates a projection; Terraform outputs stream ARN.

### CODE REFERENCE CARD

**a) AWS SDK v3:** stream APIs live in `@aws-sdk/client-dynamodb`:

```js
import {
  GetShardIteratorCommand,
  GetRecordsCommand,
  ListStreamsCommand,
} from "@aws-sdk/client-dynamodb";

const { Streams } = await ddbRaw.send(new ListStreamsCommand({ TableName: "orders" }));
const { ShardIterator } = await ddbRaw.send(
  new GetShardIteratorCommand({
    StreamArn: Streams[0].StreamArn,
    ShardId: Streams[0].Shards[0].ShardId,
    ShardIteratorType: "LATEST", // TRIM_HORIZON | AT_SEQUENCE_NUMBER | AFTER_SEQUENCE_NUMBER
  }),
);
// poll loop: GetRecords → handle → save NextShardIterator (never reprocess: track SequenceNumber)
```

**b) AWS CLI:**

```bash
aws dynamodb describe-table --table-name orders --query 'Table.StreamSpecification'
aws dynamodb list-streams --table-name orders
aws dynamodb describe-stream --stream-arn <arn>
aws dynamodb put-item --table-name orders \
  --item '{"pk":{"S":"SESSION#1"},"sk":{"S":"META"},"expiresAt":{"N":"1"}}'   # TTL candidate
```

**c) Terraform:**

```hcl
resource "aws_dynamodb_table" "orders" {
  # ... P3-M1 block plus:
  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"   # KEYS_ONLY | NEW_IMAGE | OLD_IMAGE
  ttl { attribute_name = "expiresAt", enabled = true }
}
output "orders_stream_arn" { value = aws_dynamodb_table.orders.stream_arn }
```

**d) Standard practice:** consumers must be idempotent (at-least-once delivery); checkpoint sequence numbers; TTL expiry is **eventual (up to 48h on real AWS)** — never use TTL for hard deadlines; streams ≠ ordering guarantee across partitions.

**Emulator caveat:** TTL deletion timing is emulator-defined (verify — docs don't state exact latency); real AWS: up to 48h. _Interview:_ "on real AWS TTL is best-effort within 48 hours, so authorization caches must check `expiresAt` on read, not assume deletion."

**Interview talking points:** (1) Stream view types and cost? (2) How do you handle shard splits/reshards? (3) DynamoDB Streams vs Kinesis vs CDC-to-Redshift trade-offs? (4) Where does Lambda event-source mapping fit (P5)?

**Git checkpoint:** `"P3-M2: ttl + streams consumer pattern"`, tag `p3-m2-dynamodb-streams`

---

# PHASE 4 — SQS / SNS

## P4-M1 — Queues, DLQ, long polling, retries, idempotency

- **Prereqs:** P3-M2.
- **Services/TF concepts:** SQS standard queues, redrive policy/DLQ, visibility timeout; `aws_sqs_queue` (`visibility_timeout_seconds`, `redrive_policy` JSON via `jsonencode`), `aws_sqs_queue_policy`.
- **Express goal:** `POST /jobs` enqueues (producer); a worker loop in Express (or separate process) long-polls, processes, deletes on success, `ChangeMessageVisibility` on failure; poison messages land in DLQ after `maxReceiveCount`.
- **Build deliverable:** work queue + DLQ + worker with structured logging and a **DynamoDB idempotency table** (P3) deduplicating side effects.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-sqs
```

```js
import {
  SendMessageCommand,
  ReceiveMessageCommand,
  DeleteMessageCommand,
  ChangeMessageVisibilityCommand,
} from "@aws-sdk/client-sqs";
// producer
await sqs.send(
  new SendMessageCommand({
    QueueUrl,
    MessageBody: JSON.stringify(job),
    MessageGroupId: undefined /* FIFO only */,
  }),
);
// consumer (long poll)
const { Messages } = await sqs.send(
  new ReceiveMessageCommand({
    QueueUrl,
    MaxNumberOfMessages: 10,
    WaitTimeSeconds: 20,
    AttributeNames: ["ApproximateReceiveCount"],
  }),
);
for (const m of Messages ?? []) {
  try {
    await handle(JSON.parse(m.Body));
    await sqs.send(new DeleteMessageCommand({ QueueUrl, ReceiptHandle: m.ReceiptHandle }));
  } catch (e) {
    // visibility expiry → retry; explicit short visibility = fast retry
    await sqs.send(
      new ChangeMessageVisibilityCommand({
        QueueUrl,
        ReceiptHandle: m.ReceiptHandle,
        VisibilityTimeout: 0,
      }),
    );
  }
}
```

**b) AWS CLI:**

```bash
aws sqs get-queue-attributes --queue-url $Q --attribute-names All   # DLQ redrive config
aws sqs send-message --queue-url $Q --message-body '{"id":1}'
aws sqs receive-message --queue-url $Q --wait-time-seconds 5 --max-number-of-messages 10
curl -s localhost:4566/_ministack/sqs/messages?QueueUrl=$Q          # MiniStack admin peek
aws sqs purge-queue --queue-url $Q
```

**c) Terraform:**

```hcl
resource "aws_sqs_queue" "jobs" {
  name                       = "lab-jobs"
  visibility_timeout_seconds = 30    # MUST exceed consumer processing time (×6 rule of thumb vs Lambda)
  message_retention_seconds  = 345600
}
resource "aws_sqs_queue" "jobs_dlq" { name = "lab-jobs-dlq" }
resource "aws_sqs_queue_redrive_policy" "jobs" {
  queue_url = aws_sqs_queue.jobs.id
  policy = jsonencode({ deadLetterTargetArn = aws_sqs_queue.jobs_dlq.arn,
                        maxReceiveCount = 5 })
}
```

**d. Standard practice:** long poll (`WaitTimeSeconds=20`) not short; visibility timeout ≥ processing time; delete only after success; dedupe with idempotency keys (app-level for standard queues); never process the DLQ silently — alarm on it (P8).

**Emulator caveat:** verify **FIFO queue support** on your MiniStack version (`/docs/services/sqs` lists "queues, visibility, batches, tags" — FIFO + dedup not explicitly confirmed; treat as unverified). If unavailable, teach FIFO semantics verbally and implement dedup via DynamoDB conditional writes. _Interview:_ at-least-once + idempotent consumer is the real-AWS answer regardless.

**Interview talking points:** (1) Visibility timeout vs retention vs delay? (2) How does a DLQ prevent poison-pill loops? (3) FIFO ordering + dedup windows (5 min)? (4) When SQS vs Kafka vs Kinesis?

**Git checkpoint:** `"P4-M1: sqs queue, dlq, long-poll worker, idempotency"`, tag `p4-m1-sqs`

---

## P4-M2 — SNS fan-out + S3 event notifications (moved here for chronology)

- **Prereqs:** P4-M1.
- **Services/TF concepts:** SNS topics/subscriptions, raw message delivery, queue policy allowing SNS; S3 `PutBucketNotificationConfiguration` → SQS target; `aws_sns_topic`, `aws_sns_topic_subscription` (`protocol = "sqs"`), `aws_sqs_queue_policy` (principal `sns.amazonaws.com`), `aws_s3_bucket_notification`.
- **Express goal:** S3 object-created events flow to SQS → worker processes uploads (e.g. generates a thumbnail record); Express also publishes domain events to SNS for fan-out.
- **Build deliverable:** `lab-bucket` notification → `lab-jobs` queue; SNS topic with 2 subscriptions (SQS + second SQS/Lambda later); end-to-end: `aws s3 cp` → message visible in queue → processed entry in DynamoDB.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```js
import { PublishCommand, SubscribeCommand } from "@aws-sdk/client-sns";
await sns.send(
  new PublishCommand({ TopicArn, Message: JSON.stringify(event), Subject: "order.created" }),
); // 256KB cap; use S3/SSM for large
await sns.send(new SubscribeCommand({ TopicArn, Protocol: "sqs", Endpoint: queueArn }));
```

**b) AWS CLI:**

```bash
aws s3 cp ./f.txt s3://$B/uploads/f.txt                          # trigger event
aws sqs receive-message --queue-url $Q --wait-time-seconds 10    # expect Notification envelope
aws sns list-subscriptions-by-topic --topic-arn $T
aws s3api get-bucket-notification-configuration --bucket $B
```

**c) Terraform:**

```hcl
resource "aws_sns_topic" "events" { name = "lab-events" }
resource "aws_sns_topic_subscription" "to_jobs" {
  topic_arn = aws_sns_topic.events.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.jobs.arn
  raw_message_delivery = true        # true = no SNS envelope; pick one convention and stick to it
}
resource "aws_sqs_queue_policy" "jobs" {
  queue_url = aws_sqs_queue.jobs.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Principal = { Service = "sns.amazonaws.com" },
    Action = "sqs:SendMessage", Resource = aws_sqs_queue.jobs.arn }] })
}
resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.lab.id
  queue { queue_arn = aws_sqs_queue.jobs.arn, events = ["s3:ObjectCreated:*"], filter_prefix = "uploads/" }
  depends_on = [aws_sqs_queue_policy.jobs]   # required: policy must exist first
}
```

**d. Standard practice:** SNS is push, SQS is pull — fan-out = one topic, many queues; always attach resource policies for cross-service senders; scope notifications by prefix/suffix; `depends_on` or the policy race gives `AccessDenied` (classic real-AWS error too).

**Emulator caveat:** MiniStack docs confirm S3 notification dispatch to SQS/SNS/Lambda/EventBridge **works** (with AWS detail types). _Interview:_ explain real S3→SNS event structure, eventual consistency of notifications, and S3 EventBridge alternative (schema registry).

**Interview talking points:** (1) Fan-out vs chained queues? (2) What if one subscriber is slow (backpressure)? (3) SNS retry policy + DLQ for failed deliveries? (4) S3 event vs EventBridge for S3 — when which?

**Git checkpoint:** `"P4-M2: sns fan-out + s3 notifications to sqs"`, tag `p4-m2-sns-fanout`

---

# PHASE 5 — Lambda + API Gateway

## P5-M1 — Lambda functions, triggers, env vars, invoke from Express

- **Prereqs:** P4-M2.
- **Services/TF concepts:** Lambda functions, execution role, env vars, event source mappings (SQS), versions/aliases; `aws_lambda_function` (`filename`, `source_code_hash`, `runtime`, `handler`, `role`, `environment`), `aws_iam_role_for_lambda`-style assume-role doc, `aws_lambda_event_source_mapping`.
- **Express goal:** Express admin endpoint triggers `InvokeCommand` (RequestResponse) for sync ops; async work driven by SQS → Lambda via ESM; Lambda code shares the same `config/aws.js` pattern.
- **Build deliverable:** Node.js 20 Lambda (`index.handler`) processing the jobs queue, Terraform-managed with role + env vars; Express `POST /functions/invoke` proving sync invoke + payload echo.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-lambda
```

```js
import { InvokeCommand } from "@aws-sdk/client-lambda";
const { Payload, FunctionError, StatusCode } = await lambda.send(
  new InvokeCommand({
    FunctionName: process.env.PROCESSOR_FUNCTION,
    InvocationType: "RequestResponse", // Event = fire-and-forget (202)
    Payload: JSON.stringify(job),
  }),
);
if (FunctionError) throw new Error(`lambda failed: ${await Payload.text()}`); // error.type + errorMessage inside
```

Lambda-side handler (zip, ESM): `export const handler = async (event) => { ... return { statusCode: 200, body: ... } }` — SQS ESM sends a batch envelope; delete semantics handled by ESM (partial batch failure via `ReportBatchItemFailures` — verify MiniStack support before relying on it).

**b) AWS CLI:**

```bash
aws lambda get-function --function-name processor
aws lambda invoke --function-name processor --payload '{"id":1}' out.json && cat out.json
aws lambda list-event-source-mappings --function-name processor
aws logs tail /aws/lambda/processor --follow --endpoint-url http://localhost:4566   # see P8
```

**c) Terraform:**

```hcl
data "aws_iam_policy_document" "lambda_assume" {
  statement { actions = ["sts:AssumeRole"] principals { type = "Service", identifiers = ["lambda.amazonaws.com"] } }
}
resource "aws_iam_role" "processor" { name = "lab-processor" assume_role_policy = data.aws_iam_policy_document.lambda_assume.json }
resource "aws_lambda_function" "processor" {
  function_name = "lab-processor"
  role          = aws_iam_role.processor.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"          # VERIFY runtime supported by your MiniStack (Node runs on host per docs)
  filename         = "${path.module}/dist/processor.zip"
  source_code_hash = filebase64sha256("${path.module}/dist/processor.zip")
  environment { variables = { TABLE_NAME = aws_dynamodb_table.orders.name,
                              AWS_NODEJS_CONNECTION_REUSE_ENABLED = "1" } }
}
resource "aws_lambda_event_source_mapping" "jobs" {
  event_source_arn = aws_sqs_queue.jobs.arn
  function_name    = aws_lambda_function.processor.arn
  batch_size       = 10
}
```

- Note: `depends_on = [aws_iam_role_policy_attachment...]` before ESM or you get an eventual-consistency race (real AWS too).

**d. Standard practice:** least-privilege execution role (CloudWatch Logs + one table/queue); env vars for config, secrets never (P7); keep handler thin, logic in tested modules; provisioned concurrency only for latency-critical paths.

**Emulator caveat:** `LAMBDA_EXECUTOR=local` runs Python **and Node on host** (per docs) — not the full RIE; `LAMBDA_STRICT=1` forces Docker for fidelity; Java/.NET/Ruby zips return a **200 mock placeholder without Docker**. _Interview:_ explain cold starts, RIE vs real execution environment, VPC-attached Lambda ENIs.

**Git checkpoint:** `"P5-M1: lambda processor + sqs trigger + sync invoke"`, tag `p5-m1-lambda`

---

## P5-M2 — API Gateway (HTTP API) fronting the workload

- **Prereqs:** P5-M1.
- **Services/TF concepts:** API Gateway v2 HTTP APIs: api/integration/route/stage, proxy integrations; `aws_apigatewayv2_api` (`protocol_type = "HTTP"`), `aws_apigatewayv2_integration` (`integration_type = "AWS_PROXY"` / `HTTP_PROXY`), `aws_apigatewayv2_route`, `aws_apigatewayv2_stage` (`auto_deploy`), `aws_lambda_permission` (invoke permission for apigateway).
- **Express goal:** public HTTPS-ish endpoint path: `POST /orders` → API GW → Lambda → SQS; Express remains the local admin/debug surface hitting the same services directly.
- **Build deliverable:** deployed HTTP API with `$default` route → Lambda proxy; invoke URL end-to-end with `curl`; optional `HTTP_PROXY` integration aimed at Express for comparison.

### CODE REFERENCE CARD

**a) AWS SDK v3:** control plane via `@aws-sdk/client-apigatewayv2` (`CreateApiCommand`, `CreateIntegrationCommand`, `CreateRouteCommand`, `CreateStageCommand`, `GetRoutesCommand`); data-plane is plain `fetch` of the invoke URL.

**b) AWS CLI:**

```bash
aws apigatewayv2 get-apis
aws apigatewayv2 get-integrations --api-id <id>
aws apigatewayv2 get-routes --api-id <id>
curl -s -X POST https://<id>.execute-api.localhost.localstack.cloud:4566/orders   # verify actual host shape from get-stage
aws apigatewayv2 get-stage --api-id <id> --stage-name '$default'   # read the real invokeEndpoint
```

(Prefer reading `invokeEndpoint` from the stage over hardcoding a URL pattern — emulator URL shapes differ from real AWS.)

**c) Terraform:**

```hcl
resource "aws_apigatewayv2_api" "http" { name = "lab-http" protocol_type = "HTTP" }
resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.processor.invoke_arn
  payload_format_version = "2.0"
}
resource "aws_apigatewayv2_route" "post_orders" {
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "POST /orders"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  stage_name  = "$default"
  auto_deploy = true
}
resource "aws_lambda_permission" "apigw" {
  action = "lambda:InvokeFunction"
  function_name = aws_lambda_function.processor.function_name
  principal = "apigateway.amazonaws.com"
  source_arn = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}
output "invoke_url" { value = aws_apigatewayv2_stage.default.invoke_endpoint }
```

- Note: REST API (v1) uses `aws_api_gateway_*` resources — different names (`aws_api_gateway_resource/method/deployment/stage`). Know both exist; interviewers love the v1 vs v2 distinction.

**d. Standard practice:** validate input at the edge (JSON schema / Lambda authorizer); `$default` route + catch-all in dev only; stage variables vs env vars; enable access logging **on real AWS** (see caveat); WAF only on REST/CloudFront paths (and see caveat).

**Emulator caveat:** `AccessLogSettings` are **stored but no log events are written** (limitations page). HTTP integration back to host-run Express needs a routable address (`host.docker.internal` / shared `DOCKER_NETWORK`) — verify. _Interview:_ explain real API GW access logs, throttling (`429`), usage plans, WAF association, and REST vs HTTP API feature deltas (price, stages, JWT auth).

**Interview talking points:** (1) HTTP API vs REST API? (2) How does the proxy integration contract work (status/headers/body)? (3) Where do you put auth — Cognito/JWT authorizer vs Lambda authorizer? (4) Caching, throttling, and cost levers?

**Git checkpoint:** `"P5-M2: apigw http api -> lambda proxy integration"`, tag `p5-m2-apigateway`

---

# PHASE 6 — EventBridge / Step Functions

## P6-M1 — EventBridge buses, rules, targets; Express as producer

- **Prereqs:** P5-M2.
- **Services/TF concepts:** custom event buses, rules (event pattern vs schedule), targets, archives; `aws_cloudwatch_event_bus`, `aws_cloudwatch_event_rule` (`event_bus_name`, `event_pattern`), `aws_cloudwatch_event_target`, `aws_cloudwatch_event_archive`.
- **Express goal:** `POST /events` publishes domain events (`PutEventsCommand`) to a custom bus; rules route by pattern to SQS (verified target) — decoupled consumers.
- **Build deliverable:** custom bus `lab-domain`, rule matching `source = ["app.orders"]` + `detail-type ["OrderCreated"]` → jobs queue; event archive for replay demos.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-eventbridge
```

```js
import { PutEventsCommand } from "@aws-sdk/client-eventbridge";
await eb.send(
  new PutEventsCommand({
    Entries: [
      {
        Source: "app.orders",
        DetailType: "OrderCreated",
        Detail: JSON.stringify({ orderId, total }), // JSON string, ≤ 1KB total entry (256KB batch)
        EventBusName: process.env.EVENT_BUS,
      },
    ],
  }),
);
// check Results[i].ErrorCode/Message — PutEvents is batched and partially-fails silently if unchecked
```

**b) AWS CLI:**

```bash
aws events list-event-buses
aws events list-rules --event-bus-name lab-domain
aws events list-targets-by-rule --rule order-created --event-bus-name lab-domain
aws events put-events --entries file://entries.json
aws events disable-rule --name order-created --event-bus-name lab-domain   # pause a path
```

**c) Terraform:**

```hcl
resource "aws_cloudwatch_event_bus" "domain" { name = "lab-domain" }
resource "aws_cloudwatch_event_rule" "created" {
  name           = "order-created"
  event_bus_name = aws_cloudwatch_event_bus.domain.name
  event_pattern = jsonencode({
    source      = ["app.orders"]
    detail-type = ["OrderCreated"]
    detail      = { status = ["new"] }
  })
}
resource "aws_cloudwatch_event_target" "jobs" {
  rule           = aws_cloudwatch_event_rule.created.name
  event_bus_name = aws_cloudwatch_event_bus.domain.name
  arn            = aws_sqs_queue.jobs.arn
}
resource "aws_cloudwatch_event_archive" "domain" {
  name             = "lab-domain-archive"
  event_bus_name   = aws_cloudwatch_event_bus.domain.name
  retention_days   = 7
}
```

- Note: since provider v5.x event resources moved toward `aws_cloudwatch_event_*` naming (older: `aws_cloudwatch_event_rule` always; some tutorials show `aws_cloudwatch_event_permission` etc.) — run `terraform providers schema -json | grep event` to confirm names for your version.

**d. Standard practice:** events are **versioned contracts** (`detail-type` + schema, add fields never break); one bus per domain (not the default bus) in real systems; always check `PutEvents` results; prefer EventBridge over SNS when you need content-based routing.

**Emulator caveat:** API Destination retry pipeline not modeled (stored, dropped on failure); Pipes only deliver DynamoDB Streams → SNS. SQS/Lambda targets fine. _Interview:_ explain real retry (185 attempts/24h), DLQ-on-target-failure, and Event Archive/Replay for incident reprocessing.

**Interview talking points:** (1) SNS vs EventBridge vs SQS decision matrix? (2) Schema Registry / OpenAPI event schemas? (3) Scheduled rules vs rate expressions? (4) How do you version a breaking event change?

**Git checkpoint:** `"P6-M1: eventbridge bus, pattern rule -> sqs, archive"`, tag `p6-m1-eventbridge`

---

## P6-M2 — Step Functions orchestration + Pipes

- **Prereqs:** P6-M1.
- **Services/TF concepts:** state machines (ASL JSON), tasks/choices/wait/parallel, execution semantics (exactly-once vs at-least-once), sync vs async exec; `aws_sfn_state_machine` (`definition = jsonencode(...)`, `role_arn`, `logging_configuration`), `aws_pipes_pipe` for DDB Streams → SNS.
- **Express goal:** Express kicks off executions (`StartExecutionCommand`) and polls `DescribeExecution`; a workflow coordinates multi-step business logic (reserve → notify → finalize) with Lambda tasks; optional Pipes link P3 stream → SNS topic.
- **Build deliverable:** `order-flow` state machine (Task → Choice → Wait → Succeed/Fail), Terraform-managed, triggered from Express, execution history readable via CLI; one Pipe from orders stream to SNS.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-sfn
```

```js
import { StartExecutionCommand, DescribeExecutionCommand } from "@aws-sdk/client-sfn";
const { executionArn } = await sfn.send(
  new StartExecutionCommand({
    stateMachineArn: process.env.ORDER_FLOW_ARN,
    input: JSON.stringify({ orderId }),
  }),
);
// poll (no waiter builtin for all cases — poll with backoff):
const exec = await sfn.send(new DescribeExecutionCommand({ executionArn }));
// exec.status: RUNNING | SUCCEEDED | FAILED | TIMED_OUT | ABORTED
// for demos: StartSyncExecutionCommand (only valid for STANDARD? — verify: sync exec is EXPRESS-only on real AWS)
```

⚠️ Verify sync-exec rules for your setup: on real AWS `StartSyncExecution` works only for **EXPRESS** machines. If MiniStack differs, use async start + poll.

**b) AWS CLI:**

```bash
aws stepfunctions list-state-machines
aws stepfunctions describe-state-machine --state-machine-arn $ARN
aws stepfunctions start-execution --state-machine-arn $ARN --input '{"orderId":"1"}'
aws stepfunctions describe-execution --execution-arn $EXEC   # read history + failed task error
```

**c) Terraform:**

```hcl
resource "aws_sfn_state_machine" "order_flow" {
  name     = "order-flow"
  role_arn = aws_iam_role.sfn.arn          # needs logs:*, states:*, and target invoke perms
  definition = jsonencode({
    Comment = "order orchestration"
    StartAt = "Reserve"
    States = {
      Reserve  = { Type = "Task", Resource = aws_lambda_function.processor.arn,
                   Next = "Check" , Retry = [{ ErrorEquals = ["States.ALL"], MaxAttempts = 2,
                                              IntervalSeconds = 2, BackoffRate = 2 }] }
      Check    = { Type = "Choice", Choices = [{ Variable = "$.reserved", BooleanEquals = true,
                                                 Next = "Notify" }], Default = "Fail" }
      Notify   = { Type = "Task", Resource = "arn:aws:states:::sns:publish", Parameters = { TopicArn = ..., Message.$ = "$" }, Next = "Done" }
      Done     = { Type = "Succeed" }
      Fail     = { Type = "Fail", Error = "ReserveFailed", Cause = "stock unavailable" }
    }
  })
}
```

- Note: `Retry`/`Catch` are the reliability story; service-integration `Resource` ARN patterns (`arn:aws:states:::service:action`) are the optimized-integration pattern — exact shapes per service in AWS docs.

**d. Standard practice:** orchestrate **business workflows**, not each API call; idempotent tasks (executions can retry); catch → compensate (Saga) not retry-everything; keep ASL in JSON via `jsonencode` so Terraform diffs work.

**Emulator caveat:** `loggingConfiguration` stored but **not written** to CloudWatch Logs; no `ExecutionsStarted/Failed` metrics; `SFN_MOCK_CONFIG` provides mock task results (AWS SFN Local format). _Interview:_ explain real Step Functions durability (execution data retention 90d), Express vs Standard (cost/latency/25k events vs 250k), and when to choose EventBridge + retries instead of a state machine.

**Git checkpoint:** `"P6-M2: step functions workflow + ddb-streams pipe to sns"`, tag `p6-m2-stepfunctions`

---

# PHASE 7 — Secrets Manager / SSM Parameter Store / KMS

## P7-M1 — Config & secrets handling in Express

- **Prereqs:** P6-M2.
- **Services/TF concepts:** Secrets Manager (secret + version), SSM Parameter Store (String/SecureString, hierarchy); `aws_secretsmanager_secret`, `aws_secretsmanager_secret_version`, `aws_ssm_parameter` (`type`, `overwrite`), data `aws_secretsmanager_secret`/`aws_ssm_parameter`.
- **Express goal:** app reads DB-ish credentials from Secrets Manager and feature flags from Parameter Store **at startup with cache + rotation-aware refresh**; Terraform owns the values, app only reads.
- **Build deliverable:** `config/secrets.js` that fetches + caches a JSON secret and a `String` parameter; Express `/config` route (masked output); Terraform-created values; .env holds only the _names/ARNs_, never the secret.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-secretsmanager @aws-sdk/client-ssm
```

```js
import { GetSecretValueCommand } from "@aws-sdk/client-secretsmanager";
import { GetParameterCommand } from "@aws-sdk/client-ssm";

export async function getSecret(id) {
  const { SecretString, VersionStage } = await sm.send(new GetSecretValueCommand({ SecretId: id }));
  return JSON.parse(SecretString); // versioning: AWSCURRENT default; cache ~5 min, re-fetch on deploy
}
export async function getFlag(name) {
  const { Parameter } = await ssm.send(
    new GetParameterCommand({
      Name: name,
      WithDecryption: true, // required for SecureString
    }),
  );
  return Parameter.Value;
}
```

**b) AWS CLI:**

```bash
aws secretsmanager get-secret-value --secret-id lab/db
aws secretsmanager list-secret-version-ids --secret-id lab/db
aws ssm get-parameter --name /lab/flags/checkout --with-decryption
aws ssm get-parameters-by-path --path /lab --recursive     # bulk config load at boot
```

**c) Terraform:**

```hcl
resource "aws_secretsmanager_secret" "db" { name = "lab/db" }
resource "aws_secretsmanager_secret_version" "db" {
  secret_id     = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({ username = "app", password = var.db_password })  # var from TF_VAR env, never committed
}
resource "aws_ssm_parameter" "checkout_flag" {
  name  = "/lab/flags/checkout"
  type  = "String"        # "SecureString" for secrets-lite; KMS-backed on real AWS
  value = "on"
}
output "db_secret_arn" { value = aws_secretsmanager_secret.db.arn }   # app reads ARN from .env
```

- Note: use `lifecycle { ignore_changes = [secret_string] }` if a rotation job mutates the value, or manage rotation via `aws_secretsmanager_secret_rotation` (verify rotation-Lambda support in emulator — likely not emulated; flag it).

**d. Standard practice:** .env holds identifiers, not values; never log `SecretString`; prefer Secrets Manager for **rotating** credentials, Parameter Store for **non-secret config** (and env-var-shaped values); cache with TTL shorter than rotation window.

**Emulator caveat:** SecureString "encryption" has no real KMS enforcement locally; rotation Lambda likely unsupported (verify per-service page). _Interview:_ real cost difference (Secrets Manager ~$0.40/secret/month + KMS calls vs Parameter Store standard free, advanced tier per param), and how rotation Lambdas work (staging labels `AWSPENDING`).

**Interview talking points:** (1) Where does the app get credentials in ECS/Lambda (secrets injection) vs EC2 (IMDS)? (2) How do you rotate a DB password with zero downtime? (3) Blast radius of a leaked env var vs a leaked state file?

**Git checkpoint:** `"P7-M1: secrets manager + ssm parameter config in express"`, tag `p7-m1-secrets`

---

## P7-M2 — KMS keys, envelope encryption

- **Prereqs:** P7-M1.
- **Services/TF concepts:** KMS customer-managed keys, aliases, key policies; `aws_kms_key` (`deletion_window_in_days`, `enable_key_rotation`), `aws_kms_alias`.
- **Express goal:** encrypt/decrypt a field with `EncryptCommand`/`DecryptCommand`; ideally demonstrate **envelope encryption** (`GenerateDataKeyCommand` → data key encrypts payload → only data key under KMS).
- **Build deliverable:** `lib/crypto.js` with `encryptField/decryptField` using a CMK from Terraform output; round-trip test in Express route.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-kms
```

```js
import { GenerateDataKeyCommand, DecryptCommand } from "@aws-sdk/client-kms";
const { Plaintext, CiphertextBlob } = await kms.send(
  new GenerateDataKeyCommand({
    KeyId: process.env.KMS_KEY_ARN,
    KeySpec: "AES_256",
  }),
); // Plaintext = data key (use once, zero it); CiphertextBlob = wrapped key to store alongside payload
const { Plaintext: unwrapped } = await kms.send(
  new DecryptCommand({
    CiphertextBlob: storedWrappedKey,
    KeyId: process.env.KMS_KEY_ARN, // KeyId prevents unbound decrypt
  }),
);
```

**b) AWS CLI:**

```bash
aws kms create-key --description lab-key
aws kms encrypt --key-id alias/lab-key --plaintext fileb://plain.bin --ciphertext-blob out.bin
aws kms decrypt --ciphertext-blob out.bin --key-id alias/lab-key --query Plaintext --output text
aws kms list-aliases
```

**c) Terraform:**

```hcl
resource "aws_kms_key" "lab" {
  description             = "lab data key"
  enable_key_rotation     = true          # annual rotation on real AWS — free, do it
  deletion_window_in_days = 7
}
resource "aws_kms_alias" "lab" { name = "alias/lab" target_key_id = aws_kms_key.lab.key_id }
output "kms_key_arn" { value = aws_kms_key.lab.arn }
```

**d. Standard practice:** envelope-encrypt for anything high-volume (one KMS call per blob is slow + $0.03/10k); always pass `KeyId` on decrypt; key policies are the real permission boundary; never embed ciphertext without its `KeyId`/context (`EncryptionContext` ties ciphertext to purpose).

**Emulator caveat:** S3 SSE-KMS = headers echoed, **no real crypto** (bytes stored plaintext); KMS Encrypt/Decrypt/GenerateDataKey ops themselves round-trip per service page — verify on the slim image (`cryptography` ships in `:full`). _Interview:_ CMK vs AWS-managed vs S3-managed keys, `kms:ViaService` conditions, and why CloudTrail records every KMS use.

**Interview talking points:** (1) Envelope encryption flow on a whiteboard? (2) What does key rotation actually rotate (new backing material, same key ID)? (3) Cross-account key sharing via key policies? (4) When is client-side encryption (DARE) right?

**Git checkpoint:** `"P7-M2: kms cmk + envelope encryption helper"`, tag `p7-m2-kms`

---

# PHASE 8 — Observability (CloudWatch)

## P8-M1 — Logs & custom metrics from Express

- **Prereqs:** P7-M2.
- **Services/TF concepts:** CloudWatch Logs groups/streams, metric filters, custom metrics; `aws_cloudwatch_log_group` (`retention_in_days`), `aws_cloudwatch_metric_filter`.
- **Express goal:** every request logs to a dedicated log group via `PutLogEventsCommand` (batched, token-handling); business metrics emitted with `PutMetricDataCommand` (namespace + dimensions); correlation via `requestId`.
- **Build deliverable:** `lib/logger.js` batching log events + `lib/metrics.js` emitting `OrdersProcessed`/`ApiLatency` counters; log group & metric filter (errors → `ApiErrors` metric) in Terraform.

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```bash
npm i @aws-sdk/client-cloudwatch-logs @aws-sdk/client-cloudwatch
```

```js
import { CreateLogStreamCommand, PutLogEventsCommand } from "@aws-sdk/client-cloudwatch-logs";
import { PutMetricDataCommand } from "@aws-sdk/client-cloudwatch";

await logs.send(new CreateLogStreamCommand({ logGroupName, logStreamName })); // ignore ResourceAlreadyExists
await logs.send(
  new PutLogEventsCommand({
    logGroupName,
    logStreamName,
    logEvents: [{ timestamp: Date.now(), message: JSON.stringify({ requestId, route, ms }) }],
  }),
);
// sequenceToken: modern SDK fetches/patches it; MiniStack likely lax — catch InvalidSequenceToken and retry once
await cw.send(
  new PutMetricDataCommand({
    Namespace: "Lab/Api",
    MetricData: [
      {
        MetricName: "ApiLatency",
        Value: ms,
        Unit: "Milliseconds",
        Dimensions: [{ Name: "Route", Value: route }],
      },
    ],
  }),
);
```

**b) AWS CLI:**

```bash
aws logs describe-log-groups
aws logs get-log-events --log-group-name /lab/api --log-stream-name $(date +%F) --limit 20
aws cloudwatch get-metric-statistics --namespace Lab/Api --metric-name ApiLatency \
  --start-time ... --end-time ... --period 300 --statistics Average
aws cloudwatch put-metric-data --namespace Lab/Api --metric-data file.json
```

**c) Terraform:**

```hcl
resource "aws_cloudwatch_log_group" "api" {
  name              = "/lab/api"
  retention_in_days = 14          # never infinite (cost + compliance)
}
resource "aws_cloudwatch_metric_filter" "errors" {
  name           = "api-errors"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "?ERROR ?Exception"      # space = OR, quoted = exact phrase
  metric_transformation {
    name      = "ApiErrors"
    namespace = "Lab/Api"
    value     = "1"
    unit      = "Count"
  }
}
```

**d. Standard practice:** structured JSON logs (one line per event) — grep/Filter Insights depend on it; never log PII/secrets; high-cardinality dimensions explode cost (user IDs ≠ dimensions); log retention set from day one.

**Emulator caveat:** API GW access logs and Step Functions logs are stored-but-not-written (P5/P6); `ConcurrentExecutions` metric missing; **SQS depth metrics not tracked** — emit your own `QueueDepth` from the worker. _Interview:_ EMF (Embedded Metric Format) for high-volume logs→metrics, Logs Insights vs metric filters, and log→metric→alarm wiring (P8-M2).

**Interview talking points:** (1) Metric filter vs Logs Insights vs subscription filter? (2) How do you set an alarm on "error rate" rather than raw count? (3) What's the cost model of CloudWatch logs?

**Git checkpoint:** `"P8-M1: cloudwatch logs + custom metrics from express"`, tag `p8-m1-logging-metrics`

---

## P8-M2 — Alarms & alarm actions

- **Prereqs:** P8-M1.
- **Services/TF concepts:** CloudWatch alarms (threshold, periods, evaluation, comparison), alarm actions → SNS; `aws_cloudwatch_alarm` (`metric_name`, `namespace`, `statistic`, `period`, `threshold`, `comparison_operator`, `evaluation_periods`, `alarm_actions`, `treat_missing_data`).
- **Express goal:** DLQ-depth + error-rate alarms defined in Terraform, firing notifications to an SNS topic consumed by the app/queue — closing the observability loop.
- **Build deliverable:** two alarms (DLQ `ApproximateNumberOfMessagesVisible ≥ 1`, `ApiErrors ≥ threshold`) → SNS topic → subscription (email via ConfirmSubscription or SQS for local verification).

### CODE REFERENCE CARD

**a) AWS SDK v3:**

```js
import { PutMetricAlarmCommand, DescribeAlarmsCommand } from "@aws-sdk/client-cloudwatch";
await cw.send(
  new PutMetricAlarmCommand({
    AlarmName: "lab-dlq-not-empty",
    MetricName: "ApproximateNumberOfMessagesVisible",
    Namespace: "AWS/SQS",
    Dimensions: [{ Name: "QueueName", Value: "lab-jobs-dlq" }],
    Statistic: "Maximum",
    Period: 60,
    Evaluation_periods: 2,
    Threshold: 1,
    ComparisonOperator: "GreaterThanOrEqualToThreshold",
    AlarmActions: [process.env.ALARM_TOPIC_ARN],
    Treat_missing_data: "notBreaching",
  }),
);
```

**b) AWS CLI:**

```bash
aws cloudwatch describe-alarms --alarm-names lab-dlq-not-empty
aws cloudwatch set-alarm-state --alarm-name lab-dlq-not-empty --state-value ALARM \
  --state-reason "manual test"        # exercises the action path locally
aws sns list-subscriptions-by-topic --topic-arn $T
```

**c) Terraform:**

```hcl
resource "aws_cloudwatch_alarm" "dlq" {
  alarm_name          = "lab-dlq-not-empty"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = "lab-jobs-dlq" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  alarm_actions       = [aws_sns_topic.alarms.arn]
  ok_actions          = [aws_sns_topic.alarms.arn]
  treat_missing_data  = "notBreaching"
}
```

- Note: composite alarms (`aws_cloudwatch_composite_alarm`) and anomaly detection (`AnomalyDetection`) exist — good "level-up" answers.

**d. Standard practice:** alarm on **symptoms** (user impact) not raw causes; every alarm has an owner + runbook link in its description; `treat_missing_data` is a real decision (`missing` vs `notBreaching` vs `breaching`); action always → SNS (chat/SMS/lambda on real AWS).

**Emulator caveat:** SNS alarm actions **fire on state transition**; alarm → Lambda action is stored-but-not-invoked. SQS's built-in visible-message metrics aren't tracked → alarm on your own custom metric instead. _Interview:_ explain real alarm state machine (OK → ALARM → insufficient data), evaluation windows, and how to avoid flapping (multiple periods, hysteresis).

**Interview talking points:** (1) Composite vs simple alarms? (2) How would you alarm on "p99 latency > 500ms"? (3) Missing-data behavior choices? (4) SLO/error-budget framing vs thresholds?

**Git checkpoint:** `"P8-M2: cloudwatch alarms -> sns actions"`, tag `p8-m2-alarms`

---

# PHASE 9 — Terraform advanced

## P9-M1 — Modules, for_each/count, dynamic blocks, workspaces

- **Prereqs:** P8-M2.
- **Services/TF concepts:** module source/version, input variables & outputs, `for_each`/`count`, `dynamic` blocks, `locals`, workspaces + `terraform.workspace`, tfvars per env.
- **Express goal:** refactors repeated infra (queue+DLQ+alarms) into `infra/modules/service-queue`; app config now reads per-workspace outputs (`dev` vs `stage`).
- **Build deliverable:** one reusable module consumed twice (jobs queue + audit queue), workspace-aware variables, dynamic alarm list driven by `var.alarms`.

### CODE REFERENCE CARD

**a) AWS SDK v3:** none (config reads change only).

**b) AWS CLI:**

```bash
terraform -chdir=infra workspace new stage && terraform workspace select stage
terraform -chdir=infra plan -var-file=envs/stage.tfvars
terraform -chdir=infra state list | head        # see for_each instance keys (module.q["jobs"])
```

**c) Terraform:**

```hcl
# infra/modules/service-queue/main.tf
variable "name" { type = string }
variable "max_receive_count" { type = number, default = 5 }
resource "aws_sqs_queue" "main" { name = var.name }
resource "aws_sqs_queue" "dlq"  { name = "${var.name}-dlq" }
resource "aws_sqs_queue_redrive_policy" "main" {
  queue_url = aws_sqs_queue.main.id
  policy    = jsonencode({ deadLetterTargetArn = aws_sqs_queue.dlq.arn,
                           maxReceiveCount = var.max_receive_count })
}
output "queue_arn" { value = aws_sqs_queue.main.arn }

# consumer in root:
module "queues" {
  source   = "./modules/service-queue"
  for_each = toset(["jobs", "audit"])
  name     = "lab-${each.key}"
}
# dynamic block:
dynamic "alarm" {
  for_each = var.alarms
  content {
    alarm_name = alarm.value.name
    threshold  = alarm.value.threshold
  }
}
```

**d. Standard practice:** modules = seam for testing/reuse; flat root <300 lines; version module sources for shared modules (`source = "git::...?ref=v1.2.0"` — verify layout); `count` for toggles, `for_each` for known-key collections (state-address stability!); workspaces for _same-shape_ envs, separate roots for different shapes.

**Emulator caveat:** none beyond general state caveats; mini-state resets (`/_ministack/reset`) can orphan resources → `terraform apply` recreates (or run `terraform destroy` first). _Interview:_ explain why changing `count` on existing resources replaces them but `for_each` keys are stable, and plan-review red flags.

**Interview talking points:** (1) Module design: what's a good interface? (2) `for_each` vs `count` state implications? (3) Workspaces vs directory-per-env trade-offs? (4) How do you test a module (`terraform test` — see P9-M3)?

**Git checkpoint:** `"P9-M1: reusable queue module, for_each, dynamic blocks, workspaces"`, tag `p9-m1-tf-modules`

---

## P9-M2 — Remote state, locking, data sources, lifecycle, import/moved

- **Prereqs:** P9-M1.
- **Services/TF concepts:** `backend "s3"` with MiniStack endpoint overrides + DynamoDB lock table; data sources; `lifecycle` (`create_before_destroy`, `prevent_destroy`, `ignore_changes`, `replace_triggered_by`); `terraform import`; `moved` blocks.
- **Express goal:** unchanged (state plumbing only) — but outputs now come from a state file shared via MiniStack S3, demonstrating team-state workflow conceptually.
- **Build deliverable:** lock table + state bucket in Terraform (bootstrap), backend config switching via `-backend-config` / partial config; one `import` demo (resource created by CLI → adopted); `moved` block demo during refactor.

### CODE REFERENCE CARD

**a) AWS SDK v3:** none.

**b) AWS CLI:**

```bash
aws s3api list-buckets --query "Buckets[].Name" | grep tf-state
aws dynamodb describe-table --table-name tf-locks
terraform -chdir=infra init -backend-config=envs/dev.hcl   # re-init on backend change
terraform -chdir=infra import aws_s3_bucket.lab lab-bucket # adopt pre-existing resource
terraform -chdir=infra state mv aws_sqs_queue.old module.queues["jobs"]
```

**c) Terraform:**

```hcl
# bootstrap (created once, state stays local):
resource "aws_dynamodb_table" "locks" {
  name = "tf-locks"; hash_key = "LockID"
  attribute { name = "LockID", type = "S" }
  billing_mode = "PAY_PER_REQUEST"
}
# infra/envs/dev.hcl  (passed via terraform init -backend-config)
# backend "s3" {
#   bucket         = "tf-state"
#   key            = "lab/dev.tfstate"
#   dynamodb_table = "tf-locks"
#   region         = "us-east-1"
#   # endpoint/skip_* overrides for MiniStack — EXACT ARG NAMES depend on your TF version;
#   # verify with `terraform schema` / registry docs (S3 backend gained an `endpoints` block in
#   # recent versions; older used `endpoint` + `skip_credentials_validation`). Do not guess.
# }
# lifecycle example
resource "aws_s3_bucket" "lab" {
  bucket = var.bucket_name
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [tags]            # tags managed elsewhere
    # create_before_destroy = true      # set where replacement order matters (e.g. IAM certs)
  }
}
# during refactor:
# moved { from = aws_sqs_queue.old, to = module.queues["jobs"].aws_sqs_queue.main }
```

**d. Standard practice:** state = sensitive (encrypt at rest, restrict bucket); locking prevents concurrent applies (not a backup strategy); `import` then `plan` must be **empty** before merging; `moved` in the same PR as the refactor; data sources for "read what exists", never duplicate config.

**Emulator caveat:** backend-on-MiniStack means **state lives in an emulator you reset** — fine for learning, wrong for real teams (S3 versioning + MFA delete are the real answers; Terraform Cloud/Enterprise as managed alternative). _Interview:_ be able to describe real remote state: S3 + DynamoDB lock (+ why locking ≠ concurrency-safe-without-it), state surgery via `terraform state` commands.

**Interview talking points:** (1) What happens when apply crashes mid-way? (2) How do you recover a lost state file? (3) `terraform state rm` vs `import` vs `moved`? (4) Why is state a secret (ARNs, IPs, sometimes plaintext vars)?

**Git checkpoint:** `"P9-M2: remote state backend, lock table, import + moved demos"`, tag `p9-m2-tf-state`

---

## P9-M3 — tflint + terraform test + fmt/validate gates

- **Prereqs:** P9-M2.
- **Services/TF concepts:** `terraform fmt -check`, `terraform validate`, `terraform test` (`.tftest.hcl`, `command = plan|apply`, `assert`, `mock_provider`), tflint + aws plugin.
- **Express goal:** `npm test` + TF tests both green locally — the exact gate P10 wires into CI.
- **Build deliverable:** `infra/tests/queue.tftest.hcl` asserting outputs/plan properties; `.tflint.hcl` with `plugins { ruleset aws ... }`; root `make check` (fmt → validate → tflint → test → app tests).

### CODE REFERENCE CARD

**a) AWS SDK v3:** app tests (vitest/node:test) calling P0-M3 clients against MiniStack.

**b) AWS CLI:** none (terraform CLI is the tool).

**c) Terraform:**

```hcl
# infra/tests/queue.tftest.hcl  (terraform test — requires TF >= 1.6)
mock_provider "aws" { }          # offline: no MiniStack needed for plan-level assertions
run "queue_redrive" {
  command = plan
  assert {
    condition     = length(aws_sqs_queue_redrive_policy.main) > 0 || true  # adapt to real resource shape
    error_message = "redrive policy must be planned"
  }
}
# integration-style: command = apply against MiniStack, then assert outputs
run "applies_against_ministack" {
  command = apply
  assert {
    condition     = output.queue_arn != ""
    error_message = "queue ARN output must be set"
  }
}
```

```bash
terraform fmt -recursive -check   # CI gate
terraform validate
tflint --init && tflint           # .tflint: required_version + aws plugin (verify current plugin version)
terraform test
```

**d. Standard practice:** fmt+validate+tflint+test before every push; `mock_provider` for fast unit tests, apply-tests against emulator for integration; pin tool versions in CI so results reproduce.

**Emulator caveat:** apply-tests mutate emulator state → run `/_ministack/reset` or dedicated state dir per test run to avoid ordering flakes. _Interview:_ testing pyramid for IaC (fmt/validate static → plan assertions → apply smoke) mirrors app testing.

**Interview talking points:** (1) How do you test Terraform? (2) What can't plan-time tests catch? (3) Drift detection workflow (`plan` in CI on schedule)? (4) `check` blocks / preconditions vs postconditions?

**Git checkpoint:** `"P9-M3: tflint + terraform test + make check"`, tag `p9-m3-tf-testing`

---

# PHASE 10 — CI/CD

## P10-M1 — GitHub Actions: fmt/validate/plan + app tests on MiniStack

- **Prereqs:** P9-M3.
- **Services/TF concepts:** pipeline stages (static → plan → test → apply gated by environment), artifacts, secrets; MiniStack as CI dependency (container or `services:`).
- **Express goal:** PR runs: `npm ci && npm test` (integration suite hits MiniStack service container) + `tflint/fmt/validate/plan`; plan output posted as PR comment; apply only on merge to `main` behind an `environment:` approval; **tag pushed on green**.
- **Build deliverable:** `.github/workflows/ci.yml` + `plan.yml` (or single workflow, two jobs) passing on a real PR; failure red on broken fmt.

### CODE REFERENCE CARD

**a) AWS SDK v3:** none new — tests already use shared clients with `AWS_ENDPOINT_URL=http://localhost:4566`.

**b) AWS CLI:** used inside workflow steps for smoke checks (`aws s3api list-buckets` after apply job).

**c) Terraform:** workflow steps only:

```yaml
# .github/workflows/ci.yml (shape — verify current action versions on GitHub Marketplace)
name: ci
on: { pull_request: {}, push: { branches: [main] } }
jobs:
  verify:
    runs-on: ubuntu-latest
    services:
      ministack:
        image: ministackorg/ministack:latest # pin a version tag for reproducibility
        ports: [4566:4566]
        options: >-
          --health-cmd "python -c \"import urllib.request;urllib.request.urlopen('http://localhost:4566/_ministack/health')\""
          --health-interval 10s --health-timeout 3s --health-retries 10
    env:
      AWS_ENDPOINT_URL: http://localhost:4566
      AWS_ACCESS_KEY_ID: test
      AWS_SECRET_ACCESS_KEY: test
      AWS_DEFAULT_REGION: us-east-1
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 20, cache: npm }
      - run: npm ci
      - uses: hashicorp/setup-terraform@v3
        with: { terraform_version: 1.9.x } # pin exact version you tested locally
      - run: terraform -chdir=infra fmt -check -recursive
      - run: terraform -chdir=infra init -backend=false && terraform -chdir=infra validate
      - run: npx tflint --chdir=infra || true # tighten to hard-fail once clean
      - run: terraform -chdir=infra plan -input=false -out=tfplan
      - run: npm test
      - uses: actions/upload-artifact@v4
        with: { name: tfplan, path: infra/tfplan }
  # apply job: needs: verify, if: github.ref == 'refs/heads/main',
  # environment: production (requires reviewer approval), then terraform apply tfplan + git tag
```

**d. Standard practice:** PR = plan only, never apply; artifacts not logs for plans; pin every action by version (supply chain); secrets via GitHub Environments, never repo vars for real creds; the emulator in CI must be **stateless** (no persistence env).

**Emulator caveat:** CI pulls the slim image — anything needing `:full` (Athena/SAM/IoT) fails with a pointer error; GH-hosted runners have Docker so ECS/Lambda-docker paths work, but keep CI tests on fast host-run services. _Interview:_ explain real pipeline safety (OIDC role assumption instead of static AWS keys, branch protection, plan artifacts, drift-detection cron).

**Interview talking points:** (1) How do you make `terraform plan` deterministic in CI? (2) OIDC federation from GitHub → AWS (no long-lived keys)? (3) Blue/green vs canary vs rolling for infra? (4) What belongs in a monorepo pipeline vs split repos?

**Git checkpoint:** `"P10-M1: gh actions ci with ministack service, terraform gates"`, tag `p10-m1-cicd`

---

# PHASE 11 — Capstone

## P11-M1 — Event-driven order system (multi-service, ties everything together)

- **Prereqs:** all previous (P0-M1 → P10-M1).
- **Services/TF concepts:** composition of S3 + IAM + DynamoDB + SQS/SNS + Lambda + API GW + EventBridge + Step Functions + Secrets/SSM/KMS + CloudWatch + TF modules/workspaces/state/testing + CI.
- **Express goal:** Express = admin/debug API over the whole system: presigned receipt upload (S3), order submission (API GW→Lambda→SQS path OR Express→SQS), status read (DynamoDB GSI), event replay (EventBridge archive), execution trigger (Step Functions), health/metrics/alarms dashboards via CLI.
- **Build deliverable:** one `infra/` using the P9 module(s), one `app/` consuming outputs through the P0 shared-config pattern, README architecture diagram + runbook; CI green; tagged `capstone-v1`.

### CODE REFERENCE CARD

**a) AWS SDK v3:** no new packages — reuse singletons from `config/aws.js`; the card here is the **composition rule**: each service gets one file in `app/src/services/` importing the shared client; business routes call services, never raw clients inline.

**b) AWS CLI (smoke script `scripts/smoke.sh`):**

```bash
# end-to-end proof, run after terraform apply
aws s3 cp fixtures/receipt.png s3://$BUCKET/uploads/r.png          # event → queue
aws sqs receive-message --queue-url $JOBS_Q --wait-time-seconds 10 # consumed by Lambda
aws dynamodb query --table-name orders --index-name gsi1 --key-condition-expression "gsi1pk = :p" ...
aws stepfunctions start-execution --state-machine-arn $FLOW --input '{"orderId":"e2e-1"}'
aws cloudwatch describe-alarms --state-value ALARM                 # expect none after settle
curl -s localhost:3000/health | jq
```

**c) Terraform:** no new resource types — the deliverable is structure:

```
infra/
├── versions.tf provider.tf backend(.hcl)      # P0-M2, P9-M2
├── main.tf                                     # composition root, <300 lines (P9-M1)
├── modules/{service-queue, observability, ...} # P9-M1
└── tests/*.tftest.hcl                          # P9-M3
```

**d. Standard practice:** capstone = evidence: every module's "standard practice" rule appears somewhere in the code; README documents **why** each service was chosen (interview script); tags/releases mark the demoable state.

**Emulator caveats (aggregate):** IAM lax unless `AUTH=true`; SQS depth metric custom; API GW/SFN logs not written; alarm→Lambda action not invoked; no real VPC/DNS/KMS-SSE. README must contain a "Real AWS differences" section — this itself is a portfolio talking point.

**Interview talking points:** full-loop questions: (1) walk me through `POST /orders` end-to-end; (2) where does this break at 10× load and how do you fix it (queue depth, GSI hot keys, Lambda concurrency); (3) cost breakdown of this architecture; (4) DR story (theory track covers it); (5) security review of the system (roles, secrets, bucket policy, KMS).

**Git checkpoint:** `"P11-M1: capstone event-driven order system"`, tag `capstone-v1` (+ annotated release with demo script)

---

# THEORY-ONLY TRACK (no code — per hard constraints)

MiniStack either doesn't emulate these faithfully or they're networking/global by design (see limitations: "Impossible locally"). Covers: **VPC networking, Route 53, HA/multi-AZ, multi-region/DR, S3 storage-class tiering, load balancing + Auto Scaling, RDS/Aurora + caching, CloudFront/edge, cost optimization.**

> **Course mapping honesty:** Stéphane Maarek's SAA-C03 course section titles vary by edition. Use the search terms given (his sections are named along the lines shown); confirm exact lecture titles in _your_ copy of the course. Mapping = "course section you should re-watch", not a verbatim citation.

### 1. VPC networking (subnets, route tables, NACLs, peering, Transit Gateway) — **Must know**

- **Course:** "Amazon VPC Deep Dive" / "VPC, Subnets & Route Tables" section; peering & TG under "Hybrid Networking / Direct Connect & VPN".
- **Must explain:** route table as the subnet's "router" (local route always present); NACL (stateless, subnet-level, numbered rules) vs security group (stateful, ENI-level, no deny); when peering (non-overlapping CIDRs, no transitive) vs Transit Gateway (hub-and-spoke, route tables on TG); NAT vs IGW vs VPC endpoints (PrivateLink) for egress/cost.
- **Whiteboard prompts:** (1) 3-tier app across 2 AZs — draw subnets, route tables, NAT placement, and justify AZ count; (2) two VPCs must talk — peering vs TG vs VPN, with cost/limits; (3) "our EC2 can't reach S3 — diagnose" (SG egress? route table? NAT? endpoint policy?).
- **Priority:** Must know.

### 2. Route 53 & DNS — **Must know**

- **Course:** "Route 53" section (routing policies subsections).
- **Must explain:** routing policy types (simple, weighted, latency, failover, geoproximity/geolocation) and health-check coupling; alias vs CNAME; public vs private hosted zones; TTL/DNS propagation trade-off; registrar/NS handoff.
- **Whiteboard prompts:** (1) blue/green with 10%/90% traffic split; (2) active-passive DR with RTO-driven failover; (3) latency-based global routing + DNSSEC considerations.
- **Priority:** Must know.

### 3. HA / multi-AZ design — **Must know**

- **Course:** "Highly Available & Fault-Tolerant Architectures" / "Resilient Architectures" sections.
- **Must explain:** stateless tiers, horizontal scaling, AZ blast radius, ELB health checks, RDS Multi-AZ (sync standby, failover) vs read replicas (scaling reads, not HA); SQS/SNS as decoupling buffers; the "what fails together" question.
- **Whiteboard prompts:** (1) make a single-AZ web app HA with cost tiers; (2) RDS: Multi-AZ + replicas — draw and explain each; (3) design for "AZ out" for an order system (capstone reuse!).
- **Priority:** Must know.

### 4. Multi-region & DR (RPO/RTO) — **Must know**

- **Course:** "Disaster Recovery" subsection under resilient architectures.
- **Must explain:** strategies ladder — backup & restore → pilot light → warm standby → active-active, mapped to RPO/RTO vs cost; S3 CRR, DynamoDB global tables, Aurora Global Database, Route 53 failover; data sovereignty.
- **Whiteboard prompts:** (1) pick a DR strategy given RPO=1h/RTO=15m and budget; (2) active-active multi-region with conflict resolution (DDB last-writer-wins); (3) "restore from ransomware" — what's the copy strategy (immutable vault, air-gapped)?
- **Priority:** Must know.

### 5. S3 storage classes & tiering — **Good to know**

- **Course:** "Amazon S3" section (storage classes & lifecycle subsection).
- **Must explain:** Standard → IA → One Zone-IA → Glacier IR/Instant/Deep, retrieval times/costs/min durations; when lifecycle beats manual management; intelligent-tiering vs rules; S3 Replication + transition interaction.
- **Whiteboard prompts:** (1) 10TB logs accessed 3×/year — design the lifecycle; (2) compliance retention (WORM, Object Lock, Vault Lock); (3) migration from on-prem (Transfer Family/Snowball, Storage Gateway) with validation.
- **Priority:** Good to know.

### 6. Load balancing & Auto Scaling — **Good to know**

- **Course:** "ELB" and "Auto Scaling" sections.
- **Must explain:** ALB (L7, host/path routing, HTTPS termination) vs NLB (L4, static IP, TLS passthrough) vs Gateway/GLB; target groups & health checks; ASG policies (step/target tracking), warm pools, instance refresh, mixed instances/Spot; scaling metrics choice.
- **Whiteboard prompts:** (1) ALB vs NLB decision for gRPC/WebSocket/static IP; (2) ASG policy for CPU p70 with 500 concurrent users; (3) fix "502s after deploy" (health check grace, draining, deregistration delay).
- **Priority:** Good to know.

### 7. RDS/Aurora & caching — **Good to know** (MiniStack runs real Postgres containers, but keep curriculum theory per constraints)

- **Course:** "RDS, Aurora & ElastiCache" sections.
- **Must explain:** Multi-AZ vs replicas vs Aurora (storage autoscaling, serverless v2, global, fast clone); DynamoDB vs RDS decision (from P3-M1); ElastiCache Redis (cluster mode, eviction, TTL) vs Memcached; ElastiCache-aside pattern; connection pooling (RDS Proxy).
- **Whiteboard prompts:** (1) read-heavy app at 50k reads/s — cache placement + invalidation; (2) Aurora Serverless v2 vs provisioned cost/usage; (3) schema migration strategy with zero downtime (expand/contract).
- **Priority:** Good to know.

### 8. CloudFront & edge — **Good to know**

- **Course:** "CloudFront" + "Global Infrastructure" sections.
- **Must explain:** origins, cache behaviors, TTL + invalidation cost, OAC vs legacy OAI, signed URLs/cookies, Lambda@Edge/CloudFront Functions, WAF association; edge vs regional services.
- **Whiteboard prompts:** (1) speed up a static+API origin with correct cache keys; (2) secure a private S3 bucket for CloudFront (OAC); (3) where does TLS termination belong?
- **Priority:** Good to know.

### 9. Cost optimization & Well-Architected — **Must know**

- **Course:** "Billing & Pricing" / "Well-Architected Framework" sections.
- **Must explain:** pricing models (on-demand vs SP vs RI vs Spot), the Well-Architected six pillars, cost of this capstone's services (DDB RCU/WCU, Lambda GB-s, CW logs/alarms, S3 requests), tagging strategy & budgets/alerts, right-sizing.
- **Whiteboard prompts:** (1) cut this capstone's bill 40% without code changes; (2) when Spot is safe (stateless workers + ASG); (3) tag policy + cost allocation for 3 teams.
- **Priority:** Must know.

---

# CROSS-CUTTING

## Interview readiness map

| Interview theme          | Covered by (hands-on)                                    | Covered by (theory)                      |
| ------------------------ | -------------------------------------------------------- | ---------------------------------------- |
| IaC / Terraform          | P0-M2, P9-M1, P9-M2, P9-M3, P10-M1                       | —                                        |
| Security / IAM / secrets | P2-M1, P2-M2, P7-M1, P7-M2                               | SCPs, KMS key policies (deep)            |
| Event-driven design      | P4-M1, P4-M2, P6-M1, P6-M2, P11-M1                       | SNS/SQS/Kinesis selection, decoupling    |
| Data modeling            | P3-M1, P3-M2                                             | DynamoDB capacity/tuning depth           |
| Reliability / resilience | P4-M1 (DLQ), P5-M1 (retries), P6-M2 (retry/catch), P8-M2 | multi-AZ, DR, RPO/RTO (theory 3–4)       |
| Observability            | P8-M1, P8-M2                                             | Logs Insights, X-Ray, SLOs               |
| State management         | P0-M2, P9-M2                                             | remote state security, locking at scale  |
| Networking               | — (theory only)                                          | VPC, Route 53, LB/ASG (theory 1–2, 6)    |
| CI/CD & testing          | P9-M3, P10-M1                                            | pipeline security, OIDC, drift detection |
| Cost                     | outputs of every module (tagging)                        | theory 9                                 |
| Edge/global              | — (theory only)                                          | CloudFront, multi-region (theory 4, 8)   |

## Pacing plan (~1 hour/day, 6 days/week)

| Week     | Module(s)       | Focus                                                                   |
| -------- | --------------- | ----------------------------------------------------------------------- |
| 1        | P0-M1 → P0-M3   | setup + endpoint reference + skeleton                                   |
| 2        | P1-M1, P1-M2    | S3                                                                      |
| 3        | P2-M1, P2-M2    | IAM (+ Maarek IAM review)                                               |
| 4        | P3-M1, P3-M2    | DynamoDB                                                                |
| 5        | P4-M1, P4-M2    | SQS/SNS                                                                 |
| 6        | P5-M1, P5-M2    | Lambda + API GW                                                         |
| 7        | P6-M1, P6-M2    | EventBridge + Step Functions                                            |
| 8        | P7-M1, P7-M2    | Secrets/SSM/KMS                                                         |
| 9        | P8-M1, P8-M2    | CloudWatch                                                              |
| 10–11    | P9-M1 → P9-M3   | Terraform advanced (3 modules → 1.5 wks)                                |
| 12       | P10-M1          | CI/CD                                                                   |
| 13–14    | P11-M1 + buffer | capstone, README, demo rehearsal                                        |
| parallel | theory track    | 2 evenings/week: theory items 1, 2, 3, 4, 9 first (Must know), then 5–8 |

Buffer weeks absorb MiniStack quirks (emulator gaps cost real time). Tag every module — a missed tag = missed progress record.

## Portfolio talking points the capstone should enable (5–8)

1. **"I wired real infrastructure to a real app"** — Terraform outputs → shared SDK config → service calls; no hardcoded ARNs anywhere (P0-M2 discipline).
2. **Event-driven decoupling, end to end** — S3 event → SQS → Lambda → EventBridge → Step Functions, with DLQs and idempotency (P4/P5/P6/P11).
3. **Least-privilege by construction** — identity + roles + STS sessions + policy documents, with honest discussion of emulator `AUTH` caveats and real AWS evaluation order (P2).
4. **Observability loop** — logs → metric filters → alarms → SNS, plus knowing which metrics the emulator _doesn't_ emit and what you'd use instead (P8).
5. **IaC maturity** — modules, for_each, remote state + locking, import/moved, tflint, `terraform test`, CI plan-only gates (P9/P10).
6. **Secrets hygiene** — identifiers in `.env`, values in Secrets Manager, KMS envelope encryption, rotation story (P7).
7. **Honest emulator↔AWS translation** — a "Real AWS differences" README section proving you know what local success does and doesn't prove (all phases).
8. **Testing story** — mocked-provider unit tests + apply-tests against a local AWS + smoke script as the demo (P9-M3/P10/P11).
