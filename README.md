# StrataStack: Automated 3-Tier AWS Deployment

A Node.js + PostgreSQL application on AWS, provisioned with Terraform and deployed by GitHub Actions. It is designed to stay inside the AWS Free Tier (no NAT Gateway) while keeping the database isolated.

![StrataStack project overview](docs/images/infographic.png)

## Architecture

```
Internet
   │ HTTP :80
   ▼
┌──────────────────────── VPC 10.0.0.0/16 ────────────────────────┐
│  Public subnets (AZ-a, AZ-b)                                     │
│   Tier 1: Application Load Balancer   [alb_sg: 80 from 0.0.0.0/0]│
│        │ :3000                                                   │
│   Tier 2: EC2 Auto Scaling Group      [app_sg: 3000 from alb_sg] │
│        │ :5432                        (min 1 / desired 1 / max 2)│
│  ─ ─ ─ ▼ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ │
│  Private DB subnets (AZ-a, AZ-b), no route to the internet       │
│   Tier 3: RDS PostgreSQL db.t3.micro  [db_sg: 5432 from app_sg]  │
└──────────────────────────────────────────────────────────────────┘
```

| Tier | Service | Notes |
|---|---|---|
| 1 | Application Load Balancer | Listener :80, target group :3000, health check `/health` |
| 2 | EC2 ASG (`t3.micro`) | Amazon Linux 2023, Node 20 + PM2 via `user_data`, SSM-managed (no SSH keys) |
| 3 | RDS PostgreSQL 16 | `db.t3.micro`, 20 GB gp2, `publicly_accessible = false`, encrypted |

**Design decisions**
- **No NAT Gateway (~$32/mo saved).** EC2 sits in public subnets for outbound package installs. Inbound is locked to the ALB by security group chaining, so instances are not directly reachable.
- **Keyless access.** Instances use an IAM role with `AmazonSSMManagedInstanceCore`; use Session Manager instead of SSH.
- **IMDSv2 only**, encrypted storage, and no hardcoded secrets (`sensitive` Terraform variables; GitHub Secrets in CI).
- **Zero-downtime deploys.** An ASG instance refresh (100% min healthy, up to 200%) launches the replacement before removing the old instance.

### Architecture diagram

![StrataStack architecture](docs/architecture.svg)

## Screenshots

Captured from the live deployment in `eu-north-1`.

**Network (VPC resource map):** 2 public subnets, 2 private DB subnets, Internet Gateway, route tables.

![VPC resource map](docs/images/01-vpc-resource-map.png)

**Compute tier:** EC2 instance launched by the Auto Scaling Group (min 1 / desired 1 / max 2).

![EC2 instance](docs/images/02-ec2-instance.png)
![Auto Scaling Group](docs/images/06-auto-scaling-group.png)

**Entry tier:** Application Load Balancer, with the instance passing the `/health` check.

![Application Load Balancer](docs/images/03-load-balancer.png)
![Healthy target](docs/images/04-target-group-healthy.png)

**Database tier:** RDS PostgreSQL in private subnets, `Publicly accessible: No`.

![RDS](docs/images/05-rds-database.png)

**Chained security groups:** the app tier only accepts port 3000 from the ALB security group.

![Security groups](docs/images/07-security-groups.png)
![App security group](docs/images/07b-app-sg-details.png)

**API tests:** `/health`, `POST /items` and `GET /items` against the live ALB, exercising all three tiers end to end.

![curl tests](docs/images/09-curl-tests.png)

**CI/CD:** the Terraform pipeline (fmt, init, validate, plan, apply) running green in GitHub Actions.

![Infra Deploy pipeline](docs/images/08-github-actions-infra.png)

**Zero-downtime application deploys:** pushing a change under `app/` triggers an Auto Scaling Group instance refresh. A replacement instance launches and passes health checks before the old one is removed.

![App Deploy pipeline](docs/images/11-github-actions-app-deploy.png)
![ASG instance refresh](docs/images/12-asg-instance-refresh.png)

A health-check poller running every 5 seconds during the rollout shows the version flipping from `1.1.0` to `1.2.0` with no failed requests:

![Zero-downtime watcher](docs/images/10-zero-downtime-watcher.png)

## Repository layout

```
app/                Express API (GET /health, GET/POST /items)
terraform/          VPC, security groups, RDS, ALB, launch template + ASG
.github/workflows/  infra-deploy.yml, app-deploy.yml
```

## Prerequisites

1. AWS account with a **zero-spend budget** alert.
2. IAM user `terraform-deployer` (AdministratorAccess, sandbox only) and `aws configure`.
3. AWS CLI v2, Terraform ≥ 1.6, Git, Node.js ≥ 20.
4. **This GitHub repo must be public**, because instances `git clone` it over HTTPS on boot.

## Deployment

### 1. Bootstrap remote state (once)

```bash
aws s3api create-bucket --bucket tf-state-3tier-YOURNAME --region eu-north-1 \
  --create-bucket-configuration LocationConstraint=eu-north-1
aws s3api put-bucket-versioning --bucket tf-state-3tier-YOURNAME \
  --versioning-configuration Status=Enabled
aws dynamodb create-table --table-name terraform-state-lock \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH --billing-mode PAY_PER_REQUEST
```

Uncomment the `backend "s3"` block in [terraform/versions.tf](terraform/versions.tf) and set your bucket name. **Do this before enabling CI**, since CI runners are ephemeral and would otherwise lose state.

### 2. Deploy locally (first time)

```bash
cd terraform
export TF_VAR_db_username=appuser
export TF_VAR_db_password='<strong-password>'
export TF_VAR_github_repo_url=https://github.com/<you>/<repo>.git
terraform init
terraform fmt -check && terraform validate
terraform plan
terraform apply
```

The first boot takes a few minutes. Outputs: `alb_dns_name`, `rds_endpoint`, `asg_name`.

### 3. Enable CI/CD

Repository **Secrets**: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `DB_USERNAME`, `DB_PASSWORD`.
Optional repository **Variables**: `AWS_REGION` (default `eu-north-1`), `PROJECT_NAME` (default `stratastack`).

- `infra-deploy.yml`: on push to `main` touching `terraform/**`: fmt check → init → validate → plan → apply.
- `app-deploy.yml`: on push to `main` touching `app/**`: `aws autoscaling start-instance-refresh`, then waits for completion.

## Testing

```bash
ALB=$(terraform -chdir=terraform output -raw alb_dns_name)

curl -i http://$ALB/health
curl -i -X POST http://$ALB/items -H 'Content-Type: application/json' -d '{"name":"first item"}'
curl -i http://$ALB/items
```

Troubleshooting: connect through SSM Session Manager and check `/var/log/user-data.log` and `pm2 logs`.

## Cleanup

```bash
cd terraform
terraform destroy -auto-approve
```

The ALB and RDS accrue charges beyond the free-tier hours if left running, so destroy when you finish testing. The S3 bucket and DynamoDB table created in the bootstrap step are not managed by Terraform; delete them manually if you no longer need them.

## Known trade-offs

- The DB password is rendered into the launch template `user_data` (visible to anyone with `ec2:DescribeLaunchTemplateVersions`). For a production system, store it in SSM Parameter Store or Secrets Manager and fetch it at boot.
- The ALB serves HTTP only; add an ACM certificate and an HTTPS listener for real traffic.
- Single-AZ RDS keeps it free-tier; enable Multi-AZ for production.
Built as a DevOps portfolio project.