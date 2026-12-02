# Event Intelligence Platform

A DevOps portfolio project deployed on AWS EC2 with K3s. Python collectors fetch stock prices and news on a schedule, and PostgreSQL stores the results. Terraform, Ansible, GitHub Actions, and Argo CD automate infrastructure and delivery. The deployed lab includes a Grafana dashboard and Discord alerts.

## Why this project

Provisioning a cluster is only the starting point. The central problem here is keeping a small stateful data pipeline repeatable: collect on a schedule, store records safely, and make infrastructure and application changes traceable through Git.

The design separates the responsibilities:

- Terraform describes AWS infrastructure and the remote state bucket.
- Ansible configures the EC2 host over AWS Systems Manager (SSM), installs K3s and Argo CD, and creates the database Secret.
- Argo CD reconciles Kubernetes resources from this repository.
- GitHub Actions validates changes and builds only the collector images affected by source changes.
- PostgreSQL stores application data. Prometheus collects Kubernetes metrics, and Grafana brings both data sources into the dashboard.

## Architecture

~~~mermaid
flowchart TB
  Developer[Developer] --> Repo[Git repository]

  subgraph Delivery[GitHub delivery]
    direction TB
    Repo --> Actions[GitHub Actions]
    Actions -->|Build changed collector| GHCR[GHCR image]
    Actions -->|Commit SHA image tag| Repo
  end

  Repo -. GitOps manifests .-> ArgoCD[Argo CD]
  Actions -->|OIDC| AWSRole[AWS IAM role]
  AWSRole --> Terraform[Terraform]
  AWSRole --> Ansible[Ansible]
  Terraform --> VPC[VPC and public subnet]
  VPC --> EC2[Ubuntu EC2]
  Ansible -->|Configure over SSM| EC2
  Ansible -. Module file transfer .-> Transfer[(S3 transfer bucket)]
  Ansible -->|Install| K3s[K3s]
  EC2 --> K3s
  K3s --> ArgoCD
  Operator[Operator] -->|kubectl apply once| RootApp[Root Application]
  RootApp -. watches kubernetes/ .-> Repo

  subgraph Cluster[Kubernetes on EC2]
    direction TB
    ArgoCD --> Stock[Stock CronJob]
    ArgoCD --> News[News CronJob]
    ArgoCD --> PostgreSQL[PostgreSQL]
    ArgoCD --> EBSCSI[EBS CSI driver]
    ArgoCD --> Prometheus[Prometheus]
    ArgoCD --> Grafana[Grafana]
    subgraph Monitoring[Monitoring and alerting]
      Prometheus -->|Kubernetes metrics| Grafana
    end
    PostgreSQL -->|Stored stock prices and news| Grafana
    Secret[Kubernetes Secret]
    Stock --> PostgreSQL
    News --> PostgreSQL
    Secret --> PostgreSQL
    Secret --> Stock
    Secret --> News
    PostgreSQL --> PVC[2 GiB PVC]
    PVC --> SC[Encrypted gp3 StorageClass]
    EBSCSI -->|Creates and mounts| EBS[(EBS volume)]
    EBS --> PostgreSQL
  end

  GHCR -->|Image pull| Stock
  GHCR -->|Image pull| News
  Monitoring -->|Alert notifications| Discord[Discord]
  EC2 -->|GetParameter| SSM[(AWS Systems Manager Parameter Store)]
  Ansible -->|Creates Secret| Secret
  StockSource[Yahoo Finance via yfinance] --> Stock
  NewsSource[Yahoo Finance RSS] --> News
  Terraform -. State keys .-> S3[(S3 state bucket)]

  classDef github fill:#f0eaff,stroke:#7048a8,color:#2d1b45
  classDef cloud fill:#e8f1ff,stroke:#356ac3,color:#172b4d
  classDef workload fill:#e8f7ef,stroke:#31845b,color:#163c2b
  classDef storage fill:#fff3df,stroke:#c17a16,color:#50330d
  class Repo,Actions,GHCR github
  class AWSRole,Terraform,VPC,EC2,Ansible,K3s,ArgoCD cloud
  class Stock,News,PostgreSQL,Prometheus,Grafana workload
  class PVC,SC,EBSCSI,EBS,S3,Transfer storage
~~~

## Design decisions

### AWS access through OIDC and SSM

GitHub Actions uses OIDC to assume an AWS IAM role and obtain temporary credentials for Terraform and Ansible. The EC2 security group allows outbound traffic and defines no inbound rules. Ansible reaches the host through SSM, while Argo CD pulls the desired state from GitHub over an outbound connection.

The Ansible SSM connection uses a dedicated S3 bucket to transfer module files. Terraform configures encryption at rest and blocks public access on the bucket. Terraform state lives in its own bucket.

### K3s and administrative access

Ansible installs K3s with the bundled Traefik and ServiceLB components disabled. The lab uses internal Kubernetes services and gives operators on-demand access through SSM and Kubernetes port forwarding.

### Storage ownership

PostgreSQL declares its storage need through a 2 GiB PVC. The EBS CSI driver provisions an encrypted gp3 EBS volume from the StorageClass, then handles attachment and mounting for the Pod. Terraform supplies the EC2 and IAM foundation. Keeping the claim and volume under Kubernetes keeps attachment and storage lifecycle decisions with the workload.

### Separate Terraform state scopes

The backend root creates and protects the S3 state bucket. The infrastructure root manages networking, compute, and IAM and writes its state under a separate key in that bucket. Each root has its own resource graph and state.

### Short-lived collectors

The stock collector runs every five minutes and the news collector every 30 minutes. Separate CronJobs isolate their execution and let each image be rebuilt when its own source changes. PostgreSQL uniqueness constraints and `ON CONFLICT DO NOTHING` let reruns skip observations and articles that are already stored.

## Repository map

- src/ — Python collector applications and Dockerfiles.
- kubernetes/ — Argo CD Applications, Helm wrapper charts, CronJobs, and Kubernetes configuration.
- terraform/backend/ — S3 bucket and Terraform backend bootstrap.
- terraform/infra/ — AWS network, EC2, IAM, and instance outputs.
- ansible/ — K3s and Argo CD host setup and database Secret creation.
- .github/workflows/ — change detection, validation, image publishing, and infrastructure workflow definitions.
- docs/ — project blueprint, MVP scope, implementation plan, and AWS connection decisions.

## Delivery flow

After Ansible installs Argo CD, the operator applies `kubernetes/argocd/root-app.yaml` once with `kubectl`. Its source points to `kubernetes/`, where the root Kustomization includes the root Application manifest and the child Application manifests. From then on, Argo CD reconciles those Application definitions from Git, including its own root Application.

When collector source changes on `main`, GitHub Actions builds the matching image and publishes both a commit-SHA tag and `latest` to GHCR. It commits the SHA tag to the matching Kustomize manifest. Argo CD reconciles that Git change, and the deployed image tag identifies its source revision.

Infrastructure and application delivery have separate paths: Terraform describes AWS resources, Ansible configures the EC2 host, and Argo CD manages Kubernetes workloads. This separation makes each change's owner and scope visible in the repository.

## Observability

The Grafana dashboard combines Kubernetes metrics from Prometheus with stored stock prices and news from PostgreSQL. Operators can check whether a collector ran and whether it stored new records. A successful run can store zero new rows when the source returns data already in PostgreSQL.

Discord alerting is configured in the deployed AWS lab. Argo CD deploys the monitoring components, and the Grafana chart provisions the two data sources.

## Operating boundaries

The AWS deployment runs on one EC2 K3s node in `eu-central-1`. The control plane, collectors, PostgreSQL, and monitoring stack share that node, so their availability depends on it. PostgreSQL data is stored on the encrypted gp3 EBS volume.

The Ansible playbook reads the PostgreSQL admin and application passwords from Systems Manager Parameter Store as `SecureString` values on EC2. It creates the `eip-postgresql-auth` Kubernetes Secret, which PostgreSQL and both collectors reference. Ansible suppresses task output when it retrieves the passwords and creates the Secret.
