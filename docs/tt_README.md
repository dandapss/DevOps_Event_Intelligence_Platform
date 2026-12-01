# Event Intelligence Platform

Infrastructure using Application(Python), GitHub, GitHub Actions, GHCR, Kubernetes, IaC(Terraform), Grafana, Prometheus, PostgreSQL, Cloud(AWS)

## Introduction

An end to end GitOps platform built on AWS and k3s that automates scheduled financial market and news data ingestions, stateful persistence, and real-time observability.

The core challenge of this project is **operating a stateful, scheduled data pipeline reliably and reproducibly without manual server intervention**.

- **Zero-SSH & Least Privilege Infrastructure** : AWS resources are provisioned via Terraform using GitHub Actions OIDC (no static AWS credentials), and host configuration is executed over AWS Systems Manager (SSM) with zero inbound SSH ports exposed.
- **Immutable GitOps Delivery** : Application changes trigger path filtered CI pipelines that build versioned container images (SHA tags)


## Architecture

## Design Decisions

### 1. Terraform State Separation (backend & infra)
- **terraform/backend** : Provisions and manages the foundational S3 bucket used to store Terraform remote state files
- **terraform/infra** : Manages the disposable computer, networking, and IAM resources (VPC, subnet, EC2, Security Group, Instance Profile), storing its state under an isolated key inside that S3 bucket

### 2. End to End Automation Pipeline (Terraform → Ansible → Kubernetes/Argo CD)
*** Each tool owns a strictly bounded responsibility in the lifecycle ***
- **Terraform** : Provisions immutable cloud infrastructure.
- **Ansible** : Connects over AWS SSM into EC2 to install k3s, deploy Argo CD, configure 'kubectl' access, and inject runtime secrets from AWS Parameter Store.
- **Kubernetes & Argo CD** : COntinuously reconcile all platform add ons and application workloads declaratively from Git.

### 4. Egress Only Security Group
- **Why only egress** : As Ansible connects via AWS SSM Session Manager and Argo CD pulls manifests from GitHub outbound, no public ports need to be exposed and it prevents the external attack.

### 5. SSM Transfer Bucket
- 

### 6. Disabling k3s built in 'traefik' and 'servicelb'
- **Benefits gained** : Significantly reduces baseline RAM aand PCU overhead on a resource constrained single node EC2 instance, avoiding unnecessary coiontroller pods and host port bindings
- **Trade Off** : Standard Kubernetes 'Ingress' resources and LoadBalancer services are unavailable. ++Exterbak YU ubsoectuib (ex. Grafana) is instead performed securely on demand via 'kubectl port-forward'

### 7. Kubernetes Secret Creation via Ansible
- **Database Password** : Ansible fetches 'SecureString' parameters from AWS SSM Parameter Store and directly creates Kubernetes Secret in the cluster so database password never touch Git history or CI logs while operation.

### 8. Bootstrapping Argo CD via Ansible
- **Clean Handoff boundary** : Once Ansible installs Argo CD and the operator applies 'Root ArgoCD Application', GitOps takes over continuous delivery for all remaining workloads (EBS CSI, Prometheus, Grafana, PostgreSQL, and Python Collectors)

### 9. Zero inbound security & OIDC authentication
- **Decision** : No SSH service need to be open. Only authorized GitHub Action with OIDC authentication can manage host configuration.
- **Rationale** :

### 10. Storage Lifecycle Ownership via EBS CSI Driver
- **Decision** : Delegated PostgreSQL volume provisioning to Kubernetes via a '2 GB' PersistentVolumeClaim managed by the AWS EBS CSI Driver, rather than attaching an EBS volume directly in Terrafom
- **Rationale** : Keeps storage lifecycle management aligned with the Kubernetes StatefulSet ('postgresql-0') and avoids split ownership between Terraform and Kubernetes controllers

### 11. Immutable 'SHA' Tags & Path Filtered CI
- **Decision** : Built GitHub Actions workflows with path filters so only modified collectors trigger Docker builds. Pushing images tagged with the exact Git Commit SHA to GHCR and updating kubernetes manifests.
- **Rationale** : Avoids mutable 'latest' tag ambiguity in Argo CD. Enables instant rollbacks via Git history and reduces unnecessary CI build minutes.
