# AWS CI/CD Static Site Pipeline

An end-to-end CI/CD pipeline that automatically builds and deploys a static website to AWS whenever code is pushed to GitHub — no manual deploy steps.

**Push to `main` → CodePipeline triggers → CodeBuild syncs files to S3 → CloudFront cache is invalidated → live site updates within seconds.**

---

## 🏗️ Architecture

```mermaid
graph LR
    %% Entities
    Dev[Developer]
    Git[GitHub Repo]
    CF[CloudFront Distribution]
    SiteVisitor[Site Visitor]
    
    %% AWS Services (Storage)
    ArtS3[(S3 Artifact Bucket\nInternal Pipeline)]
    WebS3[(S3 Website Bucket\nPrivate Origin)]

    %% Pipeline Subgraph
    subgraph Pipeline [AWS CodePipeline]
        direction LR
        Source[Source Stage]
        Build[Build Stage\nCodeBuild]
        
        Source -- "stores source.zip" --> ArtS3
        ArtS3 -- "downloads source.zip" --> Build
    end

    %% Flow
    Dev -- "git push" --> Git
    Git -- "webhook via CodeStar" --> Pipeline
    
    %% Post-Build Actions
    Build -- "aws s3 sync" --> WebS3
    Build -- "create-invalidation" --> CF
    
    %% Delivery
    WebS3 -. "origin access via OAC" .-> CF
    CF -- "HTTPS" --> SiteVisitor
    
    %% Styling
    classDef aws fill:#FF9900,stroke:#232F3E,stroke-width:2px,color:white;
    classDef git fill:#24292e,stroke:#fff,stroke-width:2px,color:white;
    classDef general fill:#f4f4f4,stroke:#333,stroke-width:2px;
    
    class ArtS3,WebS3,Source,Build,CF aws;
    class Git git;
    class Dev,SiteVisitor general;
```

## How it works

1. **Source** — CodePipeline watches the GitHub repo via a CodeStar Connection (GitHub App) and triggers on every push to the tracked branch.
2. **Build** — CodeBuild checks out the source and runs `buildspec.yml`, which:
   - Syncs site files to the S3 bucket (`aws s3 sync`)
   - Invalidates the CloudFront cache so changes go live immediately (`aws cloudfront create-invalidation`)
3. **Serve** — CloudFront serves the site over HTTPS from the S3 origin. The bucket itself is fully private; CloudFront reaches it only via **Origin Access Control (OAC)**, enforced by a bucket policy scoped to that specific distribution.

## Stack

| Layer | Service |
|---|---|
| Source control | GitHub |
| CI/CD orchestration | AWS CodePipeline |
| Build/deploy execution | AWS CodeBuild |
| Hosting | Amazon S3 (private, OAC-only access) |
| CDN / HTTPS | Amazon CloudFront |
| IAM | Least-privilege service roles per stage |
| IaC | Terraform (this repo) |

## Repository contents

```
.
├── index.html              # site content
├── buildspec.yml            # CodeBuild instructions (sync + invalidate)
├── README.md                 # this file
└── terraform/                # Infrastructure as Code
    ├── versions.tf
    ├── variables.tf
    ├── s3_cloudfront.tf
    ├── iam.tf
    ├── codebuild.tf
    ├── pipeline.tf
    ├── outputs.tf
    └── terraform.tfvars.example
```

## Deploying this yourself

Two ways to stand this up:

- **Terraform (recommended)** — see [`terraform/`](./terraform) for the IaC that provisions the S3 bucket, CloudFront distribution, IAM roles, CodeBuild project, and CodePipeline in one apply. You still need to manually authorize a GitHub CodeStar Connection first (AWS doesn't allow this step to be scripted), then pass its ARN into `terraform.tfvars`.
- **Manual console walkthrough** — see [`Static-Site-CICD-Setup-Guide.docx`](./Static-Site-CICD-Setup-Guide.docx) for the full click-by-click steps this project was originally built with, including common errors encountered along the way (IAM permission gaps, GitHub App repo access, environment variable wiring) and how each was resolved.

## Notable design decisions

- **Origin Access Control (OAC)** instead of a public bucket or the older Origin Access Identity (OAI) — S3 stays fully private, CloudFront is the only reader, scoped via a bucket policy condition on the specific distribution ARN.
- **No separate CodePipeline "Deploy" stage** — the S3 sync and CloudFront invalidation happen directly inside the CodeBuild buildspec, which is simpler for a single static-site deploy target than wiring a dedicated deploy action.
- **Environment variables over hardcoded values** — `S3_BUCKET_NAME` and `CLOUDFRONT_DIST_ID` are injected into CodeBuild as environment variables (via Terraform) rather than hardcoded in `buildspec.yml`, so the same buildspec works across environments.

## Lessons learned building this

- CodeBuild's auto-generated service role doesn't always include CloudWatch Logs permissions — `logs:CreateLogGroup`, `logs:CreateLogStream`, and `logs:PutLogEvents` had to be added explicitly.
- CodePipeline stores source artifacts in its own auto-created S3 bucket — the CodeBuild role needs `s3:GetObject`/`s3:PutObject` on that artifact bucket too, separate from the website bucket.
- IAM policies referencing a specific CloudFront distribution ID need updating any time the distribution is recreated (e.g. after deleting and rebuilding it) — the ARN is tied to the distribution ID, not the domain name.
