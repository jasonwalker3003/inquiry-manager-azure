# Requirements: Customer inquiry manager on Kubernetes (AKS)

**Project:** inquiry-manager-azure (Project 5) · **Author:** Jason Walker · **Status:** Agreed before build

## 1. The business problem

Ridgeline Outdoor's developers deploy by hand, and releases break every few weeks. Leadership wants every change tested automatically, deployed the same way every time, approved before it reaches customers, and easy to roll back. The app itself (Project 4) doesn't change: only how it is packaged, run and released.

## 2. Scope

**In scope:** a small, non-root container image; Kubernetes on a local cluster (kind) and on AKS; a Helm chart with dev and prod settings; workload identity; Gateway API ingress; autoscaling; a GitHub Actions pipeline with tests, security scans, dev and prod environments, approval, smoke tests and automatic rollback.

**Out of scope here (later in the plan):** the same pipeline in Jenkins and Azure Pipelines (Weeks 14-16), Ansible (Weeks 17-19), Key Vault through the Secrets Store CSI driver and GitOps (capstone), HTTPS with a real domain, and AWS.

## 3. Requirements

| ID | Requirement |
| --- | --- |
| FR-1 | Every pull request runs unit tests, lint, a Terraform scan, a Kubernetes manifest check and an image vulnerability scan; any failure blocks the merge. |
| FR-2 | Every merge builds one image, tagged with the commit SHA, and deploys that same image to dev, then to prod. |
| FR-3 | Prod deploys only after a person approves them in GitHub. |
| FR-4 | A deploy that fails its readiness or smoke test is rolled back automatically. |
| FR-5 | dev and prod run side by side in one cluster, with separate databases, queues and attachment containers. |
| NFR-1 | No passwords or keys: the pipeline uses OIDC, pods use workload identity, the cluster pulls from ACR with its managed identity. |
| NFR-2 | The site stays up while a pod is deleted and during a rolling update. |
| NFR-3 | The web tier adds pods under CPU load (HPA), and the cluster adds a node when pods don't fit (cluster autoscaler, max 2 nodes). |
| NFR-4 | The cluster costs nothing in compute when stopped at the end of each session. |

## 4. Acceptance criteria

| Requirement | Test | Expected |
| --- | --- | --- |
| FR-1 | Open a pull request with a deliberately vulnerable or invalid change | The matching check fails and the merge button is blocked |
| FR-2, FR-3 | Merge a change | dev updates automatically; prod waits, then updates after approval; both run the same SHA |
| FR-4 | Merge an image that never becomes ready | dev's deploy fails, is rolled back, and prod is never touched |
| FR-5 | Submit an enquiry in dev | It appears in dev's staff page only |
| NFR-1 | Search the repo, pipeline settings and cluster for secrets | None, apart from the generated staff password in Key Vault |
| NFR-2 | Delete a web pod and run a rolling update while requesting the site every second | No failed requests |
| NFR-3 | Load test the web tier | The HPA adds pods; pending pods trigger a second node |
| NFR-4 | `az aks stop` | Nodes deallocated; cost analysis shows no node compute while stopped |
