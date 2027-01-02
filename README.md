# EcoSort | Azure End-to-End Cloud & DevOps Capstone

> **Training project:** EcoSort is a fictional recycling-facility intake application. Its recovery calculations are estimates, not measured recycling outcomes.

## 1. Project overview

EcoSort is a static HTML, CSS and JavaScript application hosted on an Azure Ubuntu VM with Nginx. It registers incoming recycling batches, validates material and weight information, rejects duplicate batch IDs, tracks processing, and retains records in browser `localStorage`.

Version 2 adds contamination percentage, estimated recoverable weight and residual weight while preserving compatibility with older V1 records.

This capstone demonstrates Terraform infrastructure provisioning, Ansible configuration, GitHub Actions CI/CD, OIDC authentication, private Azure Blob Storage releases, managed identities, deployment validation, rollback, Prometheus/Grafana monitoring and incident response.

### Technology stack

| Area | Technology |
| --- | --- |
| Cloud | Microsoft Azure |
| Infrastructure as Code | Terraform |
| Host configuration | Ansible and shell scripts |
| Operating system | Ubuntu Linux |
| Web application | HTML, CSS, JavaScript |
| Web server | Nginx |
| CI/CD | GitHub Actions |
| Authentication | GitHub OIDC federation; separate pipeline and VM runtime identities |
| Release storage | Private Azure Blob Storage; versioned ZIP and SHA-256 checksum |
| Monitoring | Prometheus, Grafana OSS, Node Exporter, Blackbox Exporter |
| Testing | Node.js built-in test runner and HTTP smoke tests |

## 2. Objectives

- Provision and validate Azure infrastructure with Terraform.
- Configure the VM and Nginx using Ansible.
- Test, package and deploy V1 and V2 through GitHub Actions.
- Authenticate the pipeline to Azure with OIDC and download artifacts on the VM with its managed identity.
- Validate releases, preserve the previous working version and roll back on failure.
- Observe application HTTP availability, response time and VM CPU/memory/disk usage.
- Demonstrate alerts, a controlled outage and recovery, with reproducible evidence.

## 3. Architecture and deployment flow

1. **GitHub:** Develop changes on feature branches, validate pull requests, merge approved changes into `main`.
2. **CI:** Run unit tests, JavaScript syntax checks and local HTTP smoke tests.
3. **Package:** Stamp version/build/commit metadata; create a versioned ZIP and SHA-256 checksum.
4. **Authenticate:** GitHub Actions uses OIDC federation for short-lived Azure access.
5. **Publish:** Upload the ZIP and checksum to a private Blob container.
6. **Deploy:** GitHub Actions independently invokes Azure VM Run Command. The VM deployment script downloads the artifacts using the **VM runtime identity**, verifies integrity, stages the release and performs checks. **Blob Storage does not invoke Run Command.**
7. **Serve:** Nginx serves the active release at `/var/www/ecosort/current`.
8. **Observe:** Blackbox Exporter probes the application; Node Exporter exposes VM metrics; Prometheus collects metrics; Grafana displays dashboards and alerts.
9. **Recover:** A failed post-deployment check restores the previous release and returns a failed deployment status.

Application and monitoring interfaces are intended to be accessed through SSH local port forwarding, rather than publicly exposed monitoring ports.

## 4. Repository structure

The following structure reflects the **local `tree` output supplied for this project**. It is not a claim that every local file should be committed to Git.

```text
Ecosort/
├── ansible/
│   ├── ansible.cfg
│   ├── inventory.ini
│   ├── monitoring.yml
│   └── playbook.yml
├── README.md
├── scripts/
│   ├── deploy.sh
│   └── deploy.sh.backup
├── site/
│   ├── app.js
│   ├── health.json
│   ├── index.html
│   ├── logic.js
│   ├── styles.css
│   └── version.json
├── terraform/
│   ├── destroy.tfplan
│   ├── infra-fixed.tfplan
│   ├── infra.tfplan
│   ├── main.tf
│   ├── output.tf
│   ├── provider.tf
│   ├── storage.tf
│   ├── terraform.tfstate
│   ├── terraform.tfstate.backup
│   ├── terraform.tfvars
│   └── variables.tf
└── tests/
    └── logic.test.js
```

**GitHub Actions:** The project documentation refers to `.github/workflows/ci-cd.yml`. Confirm that this workflow exists in the GitHub repository; it was not present in the supplied local `tree` listing. Similarly, do not claim a separate `rollback.sh`, `rollback.yml` or `monitoring/` directory unless it exists.

**Security:** Do not commit `terraform.tfstate*`, saved `*.tfplan`, sensitive `terraform.tfvars`, private keys, secrets or backup scripts containing credentials. Review files already tracked before pushing.

## 5. Prerequisites

- Python 3 for local HTTP serving.
- Node.js 20 or later for tests.
- Terraform, Azure CLI, Ansible and SSH for infrastructure/host operations.
- An Azure subscription with approved permissions and a configured GitHub OIDC trust for deployment.

## 6. Run and test locally

From the repository root:

```bash
node --version
python3 --version
node --test tests/logic.test.js
node --check site/logic.js
node --check site/app.js
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

On Windows, `py -m http.server 8000 --bind 127.0.0.1 --directory site` may be used instead of `python3`.

Open <http://127.0.0.1:8000/> and verify registration, duplicate rejection, processing, filtering and persistence after refresh.

```bash
curl -i http://127.0.0.1:8000/health.json
curl -i http://127.0.0.1:8000/version.json
```

**V1 evidence:** The recorded base test run passed 7/7 tests. Capture a fresh run for the assessment. V2 tests and their results should be reported from the actual workflow logs.

## 7. Azure infrastructure (Terraform)

The project resource group is `RG-Birlasoft13`. Infrastructure includes networking, NSG, NIC, public IP, Ubuntu VM and managed disk. Exact names/SKU and role assignments should be checked against the Azure Portal and Terraform outputs.

```bash
cd terraform
terraform fmt -recursive
terraform init
terraform validate
terraform plan
# Review the plan before applying any changes.
terraform apply
# Repeat after deployment to check for unintended drift:
terraform plan
```

Do not publish state files or plans. Confirm the backend and state-protection approach in your actual Terraform configuration. Apply/destroy only with authorization for your team workload.

## 8. Host configuration (Ansible)

The `ansible/` directory contains inventory and playbooks for host and monitoring setup. From the repository root, adjust the inventory and SSH settings for your approved environment:

```bash
ansible -i ansible/inventory.ini all -m ping
ansible-playbook -i ansible/inventory.ini ansible/playbook.yml
ansible-playbook -i ansible/inventory.ini ansible/monitoring.yml
```

Re-run playbooks and record `changed`, `failed` and `unreachable` counts to demonstrate idempotency. Check Nginx and exporter service status on the VM.

## 9. CI/CD and release management

The documented CI/CD design is:

- **CI gates:** checkout, Node setup, tests, syntax/JSON checks and HTTP smoke tests.
- **Packaging:** versioned ZIP, checksum, GitHub Actions artifact and commit/build metadata.
- **Azure access:** OIDC-federated pipeline identity with narrowly scoped permissions.
- **Artifact delivery:** upload ZIP/checksum to a private Blob container (`ecosort-releases` in the project documentation).
- **VM deployment:** Run Command starts the VM-side deployment script; the VM identity reads the private artifacts.
- **Validation:** verify checksum, required files, HTTP health and deployed version/SHA.
- **Rollback:** restore previous symlink on failed validation; keep the failed GitHub Actions job marked failed.

Release layout on the VM:

```text
/var/www/ecosort/
├── current -> releases/<active-release>
└── releases/
    ├── <previous-release>/
    └── <active-release>/
```

Check the actual workflow location, job names, run IDs, artifact IDs and deployment logs in GitHub before claiming these controls passed.

## 10. Application versions

### V1

- Register recycling batches with unique IDs.
- Validate material selection and intake weight (0.01–1000 kg).
- Reject duplicate IDs; mark batches processed; filter status.
- Show batch count and total weight; persist records in browser `localStorage`.
- Provide `health.json` and `version.json` endpoints.

### V2

- Require a whole-number contamination percentage from 0 to 100.
- Reject missing, fractional and out-of-range values.
- Calculate recoverable weight, rounded **half-up** to two decimals:

  `recoverable = intake_weight × (100 − contamination_percent) / 100`

- Calculate residual weight from intake weight minus **rounded** recoverable weight.
- Preserve V1 records and display **Not recorded** for absent V2 fields.

Example: 20 kg intake and 10% contamination yields 18 kg recoverable and 2 kg residual. These are estimates only.

## 11. Access application and Grafana

With an authorized SSH key, user and VM public IP:

```bash
ssh -N -i <key-path> \
  -L 127.0.0.1:8080:127.0.0.1:80 \
  -L 127.0.0.1:3000:127.0.0.1:3000 \
  azureuser@<VM_PUBLIC_IP>
```

- Application: <http://127.0.0.1:8080/>
- Grafana: <http://127.0.0.1:3000/>

Use the actual configured SSH username. Do not substitute the ParcelPoint public IP for EcoSort.

## 12. Monitoring, SLI/SLO and alerts

- **Blackbox Exporter:** HTTP probe success and duration; distinguish missing observations from failed probes.
- **Node Exporter:** VM CPU, memory and filesystem utilization.
- **Prometheus:** metrics scraping and queries.
- **Grafana:** dashboards, alert states and release annotations with timestamps, versions and SHAs.

**Availability SLI:** `successful observed HTTP probes / all observed HTTP probes × 100`.

**Demonstration SLO:** 99% availability; **error budget:** 1% of observed probes in the defined window. Report the observation count and window. Local probes measure VM-local availability, not internet-wide availability.

**Alert examples:** application probe failure sustained for one minute and response time over a configured 500 ms demo threshold. Document how missing monitoring data is handled.

## 13. Incident response and rollback demonstration

During a trainer-approved test window on the team's own VM:

1. Record healthy application and dashboard state.
2. Introduce a controlled Nginx outage.
3. Observe probe failure and Grafana alert transitions.
4. Inspect service status and Nginx logs.
5. Restore Nginx and verify `health.json` and alert resolution.
6. Record detection, mitigation and recovery timestamps.
7. Separately demonstrate a deliberately failing test release and automatic restoration of the previous working version.

Useful VM-side checks:

```bash
sudo nginx -t
sudo systemctl status nginx
sudo journalctl -u nginx --no-pager -n 50
curl -i http://127.0.0.1/health.json
curl -i http://127.0.0.1/version.json
readlink -f /var/www/ecosort/current
```

**Status:** V1 and V2 deployment were documented as successful. Final automatic rollback and incident-recovery evidence must be verified from actual logs and live demonstrations.

## 14. Security and cost management

- Restrict SSH in Azure NSG to an approved source IP.
- Bind Nginx and monitoring services to loopback where intended; access them through SSH tunnels.
- Use GitHub OIDC federation and separate pipeline/runtime managed identities.
- Grant only the minimum Azure RBAC roles required for artifact upload, VM deployment and artifact download.
- Keep the Blob release container private; verify ZIP files using SHA-256.
- Protect `main`, review pull requests and avoid committing secrets or Terraform state/plan files.
- Review Azure Cost Analysis and remove unused resources only after approval.

**Cost evidence (December 2026):** A screenshot showed **₹379.77 total**, **₹12.25/day average** and a **₹17,000/month displayed budget** in an Azure subscription Cost Analysis view filtered to `RG-Birlasoft13`. The filtered view also included non-EcoSort resources, so **₹379.77 must not be presented as EcoSort-only cost**. Record resource-specific costs separately if needed.

## 15. Evidence checklist for the 100-mark capstone

| Area | Evidence to present |
| --- | --- |
| Local application (10) | Local server, seven V1 tests, duplicate rejection, processing and persistence |
| Azure IaC (20) | Network/NSG/VM, reviewed Terraform plan, second plan, state hygiene |
| Host configuration (10) | Ansible idempotency, Nginx and monitoring service checks |
| GitHub Actions V1 (20) | CI/smoke gates, ZIP/checksum, OIDC, Blob/VM deployment, run/artifact IDs and SHA |
| V2 change/release (15) | Feature branch, calculation/compatibility tests, failed CI, PR, V2 version proof |
| SRE monitoring (15) | Live probe/host dashboards, annotations, alerts, SLI/SLO, logs |
| Resilience/security (7) | Controlled outage, recovery, rollback, least privilege, network, cost/cleanup |
| Documentation/defence (3) | Readable README, traceable evidence and team participation |

Use actual screenshots **with** command output, workflow run IDs, timestamps and explanations. Screenshots alone are not proof of completed controls.

## 16. Limitations

- Static browser application; `localStorage` data is not shared between devices or users.
- No central database of recycling transactions.
- Recovery values are fictional estimates, not measured outcomes.
- Local monitoring cannot independently detect a complete VM outage when the monitoring stack shares that VM.

## 17. Project status and acknowledgement

**Documented status:** V1 and V2 releases deployed; final rollback and incident recovery evidence pending verification. The project demonstrates Azure infrastructure engineering, CI/CD, secure release management, observability and SRE practices.

Developed as part of the EcoSort Azure End-to-End Cloud & DevOps Capstone.
