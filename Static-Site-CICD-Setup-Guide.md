Step-by-Step Setup Guide

This guide walks through recreating an end-to-end CI/CD pipeline that
automatically builds and deploys a static website to AWS on every push
to GitHub. It follows the exact sequence used to originally build this
project, including the real errors encountered and how each was
resolved.

# Architecture Overview

GitHub repo -\> CodePipeline (Source stage via CodeStar Connection) -\>
CodeBuild (Build stage, runs buildspec.yml) -\> S3 bucket (private
origin) -\> CloudFront distribution (HTTPS, Origin Access Control) -\>
site visitor.

CodeBuild\'s buildspec.yml handles both the deployment sync (aws s3
sync) and cache invalidation (aws cloudfront create-invalidation)
directly, so there is no separate CodePipeline deploy stage.

# Prerequisites

- An AWS account with console access

- A GitHub repository containing index.html and buildspec.yml at the
  repo root

- AWS CLI installed locally (optional, useful for verification)

# Step 1: Prepare the S3 Bucket

Create an S3 bucket to host the static site, then lock it down since
CloudFront will access it privately via Origin Access Control (OAC)
rather than a public bucket policy.

1.  Create the bucket (console or CLI)

2.  Enable versioning:

aws s3api put-bucket-versioning \--bucket YOUR_BUCKET_NAME \\
\--versioning-configuration Status=Enabled

1.  Block all public access:

aws s3api put-public-access-block \--bucket YOUR_BUCKET_NAME \\
\--public-access-block-configuration
BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# Step 2: Create the CloudFront Distribution

1.  Console -\> CloudFront -\> Create Distribution

2.  Origin domain: select your S3 bucket (choose the S3 option, not the
    S3 static-website endpoint)

3.  Origin: check \"Allow private S3 bucket access to CloudFront -
    Recommended\" --- this creates the Origin Access Control
    automatically and updates the bucket policy for you

4.  Customize origin settings: leave Connection attempts (3), Connection
    timeout (10), and Response timeout (30) at their defaults. Skip
    Origin Mutual TLS and Origin Shield (paid tiers, not needed here)

5.  Default cache behavior: set Viewer protocol policy to Redirect HTTP
    to HTTPS. Allowed HTTP methods: GET, HEAD. Cache policy:
    CachingOptimized (recommended for S3). Leave Origin request policy
    and Response headers policy blank

6.  WAF screen: choose "Do not enable security protections" (paid
    add-on, unnecessary for this project)

7.  Settings: set Default root object to index.html --- this is required
    or the CloudFront domain will error on the root path instead of
    loading index.html

8.  Review and Create distribution. It will show status "Deploying" for
    5--10 minutes before flipping to "Enabled"

*Note: If Default root object was left blank by mistake, go to the
distribution\'s General tab -\> Edit -\> set it to index.html, then
save.*

1.  Once deployed, test the CloudFront domain name (e.g.
    https://dXXXXXXXXXXXXX.cloudfront.net) loads the site over HTTPS

# Step 3: Connect GitHub via a CodeStar Connection

1.  Console -\> Developer Tools -\> Settings -\> Connections -\> Create
    connection

2.  Provider: select GitHub (not GitHub Enterprise Server --- that
    option requires a personal access token because AWS can\'t
    OAuth-redirect to a self-hosted instance)

3.  Name the connection, e.g. github-connection

4.  Click Connect to GitHub --- a popup should appear asking you to
    authorize the AWS Connector for GitHub app

*Note: If no popup appears, check your browser\'s pop-up blocker for the
AWS console domain, or try a different browser/incognito window. Browser
extensions can silently block this.*

1.  If prompted, choose which repositories to grant access to (either
    "All repositories" or select the specific repo for this project)

2.  After authorizing, return to the console and click Connect. The
    connection status should move from Pending to Available within a few
    seconds

# Step 4: Create the CodeBuild Project

1.  Console -\> CodeBuild -\> Create build project

2.  Project name: e.g. static-site-build

3.  Source provider: GitHub -\> Repository in my GitHub account -\>
    select your repo (via the connection created in Step 3) and branch

*Note: If the repository search shows "No results", the GitHub App
installation likely doesn\'t have access to that repo. Fix on the GitHub
side: Settings -\> Applications -\> Installed GitHub Apps -\> AWS
Connector for GitHub -\> Configure -\> add the repository under
Repository access. Then click the refresh icon next to the repository
search field in CodeBuild.*

1.  Environment: Managed image, Amazon Linux, Standard runtime, latest
    available image

2.  Buildspec: choose "Use a buildspec file" (picks up buildspec.yml
    from the repo root)

3.  Artifacts: No artifacts (the buildspec handles deployment directly)

4.  Service role: New service role (let AWS auto-generate one) --- note
    its name, e.g. codebuild-static-site-build-service-role

5.  Create build project

# Step 5: Grant the CodeBuild Role Permissions

The auto-generated CodeBuild service role needs explicit permissions for
S3, CloudFront, and CloudWatch Logs.

## 5a. S3 and CloudFront permissions

IAM -\> Roles -\> (your CodeBuild service role) -\> Add permissions -\>
Create inline policy -\> JSON tab:

{ \"Version\": \"2012-10-17\", \"Statement\": \[ { \"Effect\":
\"Allow\", \"Action\":
\[\"s3:PutObject\",\"s3:GetObject\",\"s3:ListBucket\",\"s3:DeleteObject\"\],
\"Resource\": \[ \"arn:aws:s3\:::YOUR_BUCKET_NAME\",
\"arn:aws:s3\:::YOUR_BUCKET_NAME/\*\" \] }, { \"Effect\": \"Allow\",
\"Action\": \[\"cloudfront:CreateInvalidation\"\], \"Resource\":
\"arn:aws:cloudfront::YOUR_ACCOUNT_ID:distribution/YOUR_DISTRIBUTION_ID\"
} \] }

## 5b. CloudWatch Logs permissions

*Note: CodeBuild\'s auto-generated role does not always include Logs
permissions. Without this, the build fails immediately in the QUEUED
phase with an ACCESS_DENIED error on logs:CreateLogStream.*

{ \"Version\": \"2012-10-17\", \"Statement\": \[ { \"Effect\":
\"Allow\", \"Action\": \[ \"logs:CreateLogGroup\",
\"logs:CreateLogStream\", \"logs:PutLogEvents\" \], \"Resource\":
\"arn:aws:logs:us-east-1:YOUR_ACCOUNT_ID:log-group:/aws/codebuild/YOUR_PROJECT_NAME:\*\"
} \] }

# Step 6: Test the CodeBuild Project Standalone

Before wiring up the full pipeline, confirm the build itself works in
isolation.

1.  CodeBuild -\> your project -\> Start build -\> Start build again to
    confirm

2.  Watch the phases: Submitted -\> Provisioning -\> Downloading source
    -\> Install -\> Pre-build -\> Build -\> Post-build -\> Completed

Common errors encountered at this stage and their fixes:

- \"Bucket name must match the regex \... Invalid bucket name ""\" ---
  caused by an unset environment variable (e.g. \$S3_BUCKET_NAME)
  referenced in buildspec.yml but never defined. Fix: either hardcode
  the bucket name in buildspec.yml, or add it as an environment variable
  under CodeBuild -\> Edit -\> Environment -\> Additional configuration
  -\> Environment variables.

- Same issue can occur for a CloudFront distribution ID variable (e.g.
  \$CLOUDFRONT_DIST_ID) used in the invalidation command --- fix the
  same way.

- AccessDenied on cloudfront:CreateInvalidation referencing a
  distribution ID that doesn\'t match your IAM policy --- usually
  happens after recreating a CloudFront distribution (new ID) without
  updating the IAM policy\'s Resource ARN to match. Update the policy\'s
  distribution ID.

Once the build completes successfully (source pulled, files synced to
S3, CloudFront invalidated), move to building the pipeline.

# Step 7: Create the CodePipeline

1.  Console -\> CodePipeline -\> Create pipeline

2.  Pipeline name: e.g. static-site-pipeline. Execution mode: Superseded
    (default). Service role: New service role

3.  Add source stage: Source provider GitHub (via GitHub App), select
    the connection from Step 3, select repo and branch, trigger on push

4.  Add build stage: Build provider AWS CodeBuild, select the project
    from Step 4

5.  Add deploy stage: click Skip deploy stage --- the buildspec already
    handles S3 sync and CloudFront invalidation directly

6.  Review and Create pipeline --- it runs automatically once
    immediately after creation

*Note: CodePipeline stores the downloaded GitHub source as a zip
artifact in its own auto-created S3 bucket (named like
codepipeline-\<region\>-\<random-id\>). The CodeBuild role needs
s3:GetObject / s3:PutObject on that artifact bucket too --- this is
separate from the website bucket and is easy to miss.*

{ \"Effect\": \"Allow\", \"Action\": \[\"s3:GetObject\",
\"s3:GetObjectVersion\", \"s3:PutObject\"\], \"Resource\":
\"arn:aws:s3\:::YOUR_PIPELINE_ARTIFACT_BUCKET/\*\" }

If the pipeline\'s first run fails on the Build stage with an
AccessDenied on the pipeline artifact bucket, add the policy above to
the CodeBuild service role, then trigger a fresh run with Release change
(not Retry --- Retry only works on the same, non-superseded execution).

# Step 8: Verify End-to-End Automation

1.  Make a small change to index.html

2.  Commit and push to the tracked branch

3.  Confirm CodePipeline triggers automatically within a few seconds,
    with no manual action needed

4.  Once the pipeline completes, hard-refresh the CloudFront URL and
    confirm the change is live

# Appendix A: Sample buildspec.yml

version: 0.2 phases: build: commands: - echo \"Build complete, nothing
to compile for static site\" post_build: commands: - aws s3 sync .
s3://\$S3_BUCKET_NAME \--delete \--exclude \".git/\*\" \--exclude
\"buildspec.yml\" - echo \"Clearing CloudFront edge cache\...\" - aws
cloudfront create-invalidation \--distribution-id \$CLOUDFRONT_DIST_ID
\--paths \"/\*\"

*Note: Using environment variables (\$S3_BUCKET_NAME,
\$CLOUDFRONT_DIST_ID) instead of hardcoded values keeps the buildspec
reusable across environments. Set these under the CodeBuild project\'s
environment variables, or via Terraform as shown in the terraform/
folder of this repo.*

# Appendix B: Troubleshooting Summary

  ------------------------------- --------------------------------------
  **Symptom**                     **Cause / Fix**

  PAT prompt during Connections   Likely selected GitHub Enterprise
  setup                           Server instead of GitHub. Recreate the
                                  connection with provider set to plain
                                  GitHub.

  Repository search shows "No     GitHub App installation doesn\'t have
  results" in CodeBuild           access to that repo. Add it under
                                  GitHub -\> Settings -\> Applications
                                  -\> Installed GitHub Apps -\>
                                  Configure.

  ACCESS_DENIED on                CodeBuild role missing CloudWatch Logs
  logs:CreateLogStream            permissions. Add logs:CreateLogGroup /
                                  CreateLogStream / PutLogEvents.

  Invalid bucket name "" in s3    Environment variable referenced in
  sync                            buildspec.yml was never set. Hardcode
                                  the value or define it in CodeBuild\'s
                                  environment variables.

  AccessDenied on                 IAM policy\'s distribution ID doesn\'t
  cloudfront:CreateInvalidation   match the current distribution (often
                                  after recreating it). Update the
                                  policy\'s Resource ARN.

  Pipeline Build stage fails with CodeBuild role needs
  AccessDenied on                 s3:GetObject/PutObject on the
  codepipeline-\*-artifacts       auto-created pipeline artifact bucket,
  bucket                          separate from the website bucket.

  "Stage can\'t be retried" error The execution is already superseded.
  in CodePipeline                 Use Release change to start a fresh
                                  run instead of Retry.
  ------------------------------- --------------------------------------
