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
<summary>Detailed Architecture (Click to expand)</summary>

<img width="1622" height="1848" alt="Seob_EIP_Diagram_Detailed" src="https://github.com/user-attachments/assets/80b93ec9-34a6-4b4e-aeef-fe3f7d8e8272" />

</details>

<img width="1428" height="706" alt="Seob_EIP_Diagram_Simple" src="https://github.com/user-attachments/assets/89537f64-845f-4b8c-a0dd-8d00c90d3da6" />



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

### Telegram Alert
<img width="1080" height="2081" alt="Seob_EIP_Alert" src="https://github.com/user-attachments/assets/e801274f-2f32-455c-b7e4-ca1dc39ba148" />

