# Event Intelligence Platform

A DevOps lab running K3s on AWS EC2. Python scripts collect stock prices and news on a schedule and save them to PostgreSQL.
Terraform, Ansible, GitHub Actions, and Argo CD handle the infrastructure setup and deployments, with Grafana and Telegram set up for monitoring and alerts.

## Why I built this

Spinning up a Kubernetes cluster is the easy part. The main goal here was to keep a small stateful data pipeline reliable and reproducible.
Run scheduled jobs, keep database records safe, and track every infrastructure and app change in Git.

Each tool handles one clear part of the job:
- **Terraform** : Sets up the AWS network, EC2 instance, IAM roles, and S3 buckets
- **Ansible** : Configures the EC2 server over AWS Systems Manager (SSM). Installs K3s and Argo CD, and creates database Secret
- **GitHub Actions** : Runs, checks, and rebuilds only the collector Docker images whose code actually changed
- **Argo CD** : Watches this repo and syncs all Kubernetes resources to the cluster
- **PostgreSQL, Prometheus, and Grafana** : Store the collected data, track cluster metrics, and show both on one dashboard

## Architecture

<details>
<summary>Simple Architecture (Click to expand)</summary>

<img width="1407" height="684" alt="image" src="https://github.com/user-attachments/assets/13b6e5e4-fc91-447e-afe3-b0ef7f76337a" />

</details>

<img width="1376" height="1848" alt="EIP Diagram" src="https://github.com/user-attachments/assets/bc768d59-5920-4c24-83fa-2a98f37701ab" />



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
  Monitoring -->|Alert notifications| Telegram[Telegram]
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


## Key design decisions

### No open SSH ports (OIDC + SSM)
- GitHub Actions uses OIDC to get temporary AWS credentials. No static access keys stored in secrets
- On the AWS side, EC2 security group blocks all inbound traffic
- Ansible connects to the instance through SSM instead of SSH
- Argo CD pulls manifests from GitHub over outbound HTTPS

### Lightweight K3s access
Ansible installs K3s without Traefik or ServiceLB to save resources. Everything runs on internal cluster services, and I accessed Grafana or Argo CD on demand via *kubectl port-forward* in SSM session.

### Kubernetes manages database storage
Rather than creating and attaching an EBS volume in Terraform, Kubernetes manages the database storage lifecycle directly. PostgreSQL requests a 2GB PersistentVolumeClaim(PVC), and Kubernetes uses the EBS CSI driver which creates an encrypted 'gp3' volume and mounts it to the PostgreSQL Pod.

### Split Terraform states
Terraform code is split into two roots:
- **terraform/backend** : Creates the S3 state bucket
- **terraform/infra** : Builds the VPC, EC2, and IAM roles
Keeping them separate avoids circular dependencies when bootstrapping from scratch.

### Idempotent collectors
The stock collector runs every 5 minutes, and the news collector runs every 30 minutes as separated CronJobs.
In PostgreSQL, unique constraints and 'ON CONFLICT DO NOTHING' ensure that re-running a job safely skips duplicate records.


## Repository layout
- **src/** : Python collector scripts and Dockerfiles
- **kubernetes/** : Argo CD Applications, Helm values, CronJobs, and Kustomize files
- **terraform/backend** : S3 bucket setup for Terraform remote state
- **terraform/infra** : VPC, EC2, IAM roles, and outputs
- **ansible/** : Server setup playbook (K3s, database Secret, and Argo CD)
- **.github/workflows/** : CI/CD pipelines for image builds and Terraform/Ansible runs


## How deployments work
1. **Bootstrap** : 
    - Run *.github/workflows/terraform_bootstrap_init.yaml* to set S3 bucket
    - Run *.github/workflows/CI.yaml* to validate each file and deploy AWS infrastructure
    - Once Ansible finishes installing Argo CD, apply *kubernetes/argocd/root-app.yaml* manually one time
2. **App updates** : Pushing changes under *src/* to *main* branch triggers GitHub Actions to build the updated image. Commit SHA tag will be updated into the Kustomize manifest, and Argo CD detects the commit and rolls out the new image
3. **Infra updates** : Terraform and Ansible run through their own workflows when infrastructure or server config files change. It keeps infra and app deployments cleanly separated


## Pictures
### Dashboard
Dashboard Location: *kubernetes/grafana/dashboard/Manage_Resource.json*
<img width="1647" height="880" alt="Seob_Manage_Resource" src="https://github.com/user-attachments/assets/c279da85-fd45-4a76-9472-cf09dedd52eb" />

Dashboard Location: *kubernetes/grafana/dashboard/Stock_Information.json*
<img width="1622" height="904" alt="Seob_Stock_Information" src="https://github.com/user-attachments/assets/b61367c9-5c2a-4700-9673-0f6b162bb37a" />

### Database
<img width="1335" height="490" alt="Seob_Database" src="https://github.com/user-attachments/assets/077bb086-d220-4285-b290-781962ef8f50" />

### Kubernetes Pods & Statefulsets
<img width="1029" height="649" alt="image" src="https://github.com/user-attachments/assets/3cff41fc-e780-4c04-a313-a39349cca599" />

