### Titre du Projet

> **Conception et Déploiement d’une Architecture Cloud Hybride Multi-Cluster Haute Disponibilité, Sécurisée (Zero-Trust) et Automatisée selon l’approche DevSecOps.**

*(B l-Darija : Ndiro W7Ed l-plateforme Cloud hybride fiha 2 dyl clusters Kubernetes merboutin b VPN, renforce b Zero-Trust o WAF, nzido déployement automatiquement b GitOps, o ila ta7 wahed l-cluster kay-kheddem l-akhor automatiquement).*

---

### 1. Problématique

Les entreprises modernes font face à trois défis majeurs lors du déploiement de leurs applications critiques dans le cloud :

1. **La continuité de service (Haute Disponibilité) :** Éviter les interruptions de service (Single Point of Failure) en cas de panne d’un serveur ou d'une région cloud.
2. **La sécurité avancée (Zero-Trust) :** Protéger les microservices contre les attaques externes (SQLi, XSS, DDoS) et internes (mouvements latéraux) tout en sécurisant les secrets et les données.
3. **L'automatisation et la gouvernance (DevSecOps) :** Réduire les erreurs humaines liées aux déploiements manuels en intégrant la sécurité dès la phase de développement (CI/CD) et en assurant une observabilité complète.

---

### 2. Objectifs du Projet

* **Infrastructure & Réseau (Layer 0) :** Simuler un environnement Multi-Cloud / Hybride (2 sites isolés) interconnecté via un tunnel VPN chiffré (**WireGuard**) et géré par Infrastructure-as-Code (**Terraform / Ansible**).
* **Orchestration & Haute Disponibilité (Layer 1 & 2) :** Déployer deux clusters Kubernetes légers (**K3s**) avec répartition de charge (**HAProxy**), basculement automatique (**Failover / Disaster Recovery**) et réplication de base de données (**PostgreSQL Master/Replica**).
* **Sécurité Zero-Trust & Edge (Layer 3) :** Mettre en place un pare-feu applicatif (**Nginx + ModSecurity WAF**), le chiffrement automatique inter-services (**mTLS via Linkerd/Istio**), des politiques réseau strictes (**Network Policies**) et une gestion centralisée des secrets (**HashiCorp Vault**).
* **Chaîne DevSecOps & GitOps (Layer 4) :** Automatiser le cycle de vie de l'application avec scan de vulnérabilités (**Trivy**), contrôle de conformité (**OPA Gatekeeper**) et déploiement continu déclaratif (**ArgoCD**).
* **Observabilité Centralisée (Layer 5) :** Surveiller les performances, les alertes et les journaux d'audit des deux clusters sur une interface unifiée (**Prometheus, Grafana & Loki**).

---

### 3. Stack Technique

* **Virtualisation / Cloud :** Proxmox VE / VirtualBox (ou Oracle Cloud Always Free) + Ubuntu Server 24.04 LTS.
* **Réseau & Load Balancing :** WireGuard VPN, HAProxy, MetalLB, Cert-Manager (TLS/HTTPS).
* **Orchestration & GitOps :** Kubernetes (K3s), Helm, ArgoCD.
* **Sécurité (DevSecOps & Zero-Trust) :** Nginx Ingress + ModSecurity (OWASP CRS), Linkerd (Service Mesh mTLS), HashiCorp Vault, Trivy, OPA Gatekeeper.
* **Données & Stockage :** CloudNativePG (PostgreSQL HA avec réplication asynchrone), Redis.
* **Monitoring & Logging :** kube-prometheus-stack (Prometheus + Grafana), Grafana Loki.

---

### 4. Livrables & Scénarios de Validation

1. **Dépôt Git (Infrastructure & Application) :** Contenant les manifestes Kubernetes, les charts Helm et les workflows CI/CD.
2. **Démonstration d’attaque bloquée :** Simulation d'une injection SQL bloquée par le WAF et tentative d'accès non chiffré rejetée par le Service Mesh.
3. **Démonstration DevSecOps :** Rejet automatique d'une image Docker vulnérable dans le pipeline CI/CD avant son déploiement.
4. **Démonstration de Disaster Recovery (Chaos Testing) :** Arrêt brutal du cluster principal (Primary) en direct et basculement automatique du trafic et de la base de données vers le cluster secondaire (Failover) en quelques secondes sans perte de données.

---
### 5. MVP — ce qui est implémenté

Le MVP reproduit l'architecture sur **une seule machine** (Docker) : chaque « site » est un cluster **K3s** (via k3d), les deux sites partagent un réseau Docker isolé qui joue le rôle du lien inter-sites.

```mermaid
flowchart LR
    client([Client]) -->|:8080| waf[Nginx + ModSecurity<br/>OWASP CRS]
    waf --> lb[HAProxy<br/>health checks / failover]
    lb -->|actif| a
    lb -.->|backup| b
    subgraph a[Site A — K3s primaire]
        ia[Traefik] --> appa[hybrid-app x2]
        appa --> pga[(CloudNativePG<br/>primary)]
    end
    subgraph b[Site B — K3s secours]
        ib[Traefik] --> appb[hybrid-app x2]
        appb --> pgb[(CloudNativePG<br/>replica cluster)]
    end
    pga ==>|réplication WAL streaming<br/>TLS mutuel| pgb
```

| Couche | Composant MVP | Où |
|---|---|---|
| L0 Réseau | Réseau inter-sites `172.28.0.0/16`, endpoint PostgreSQL cross-site | `scripts/up.sh`, `deploy/site-*/postgres.yaml` |
| L1/L2 HA | 2 clusters K3s, HAProxy actif/passif, PostgreSQL primary → replica cluster (CloudNativePG) | `edge/haproxy/`, `deploy/` |
| L3 Zero-Trust | WAF ModSecurity (OWASP CRS), NetworkPolicies default-deny, Pod Security `restricted`, ValidatingAdmissionPolicy (pas d'image `:latest`, pas de conteneur privilégié), réplication en mTLS (certificats CNPG) | `edge/`, `deploy/base/`, `deploy/policies/` |
| L4 DevSecOps | GitHub Actions : ruff + pytest, kubeconform, ShellCheck, Trivy IaC, build + **gate Trivy** (HIGH/CRITICAL) | `.github/workflows/ci.yml` |
| App | API FastAPI (`/`, `/healthz`, `/readyz`, `/api/items`) qui expose le site et le rôle de la base | `app/` |

#### Prérequis

Docker, [k3d](https://k3d.io) ≥ 5, `kubectl`, `trivy` (pour `demo-trivy`), `openssl`, `curl`, `bc`. Environ 2 vCPU / 6 Go de RAM.

#### Démarrage

```bash
make up              # crée les 2 sites, CNPG, l'app, les politiques et l'edge (~3 min)
make status          # état des 2 sites
curl localhost:8080/ # {"service":"hybrid-app","site":"site-a","db_role":"primary"}
make down            # supprime tout
```

Statistiques HAProxy : http://localhost:8404/stats

#### Scénarios de validation (section 4)

| Commande | Scénario | Résultat attendu |
|---|---|---|
| `make demo-waf` | Injection SQL et XSS envoyées à l'edge | `403` du WAF, requête légitime en `200` |
| `make demo-zero-trust` | Pod « rogue » hors namespace ; pod privilégié ; image `:latest` | Trafic bloqué par les NetworkPolicies, pods refusés à l'admission |
| `make demo-trivy` | Image de l'app vs image volontairement vulnérable (`demo/vulnerable-image`) | App acceptée, image vulnérable rejetée |
| `make demo-failover` | Écriture sur le site A, puis `docker kill` de tous les nœuds du site A | Trafic basculé vers B en quelques secondes, base B promue, donnée écrite avant la panne présente |

`make demo-all` enchaîne les quatre scénarios (le failover est destructif : relancer ensuite `make down && make up`).

#### Hors périmètre du MVP (prochaines étapes)

- Tunnel **WireGuard** entre deux VMs réelles + provisioning **Terraform / Ansible** (le MVP utilise un réseau Docker partagé).
- **Linkerd** (mTLS entre pods), **HashiCorp Vault** (secrets aujourd'hui générés par `up.sh`), **OPA Gatekeeper** (remplacé ici par `ValidatingAdmissionPolicy` natif).
- **ArgoCD** (GitOps), **MetalLB / Cert-Manager**, **Redis**.
- **kube-prometheus-stack + Loki**.
- Promotion automatique de la base (aujourd'hui déclenchée par `scripts/failover.sh`) et retour arrière (failback) vers le site A.

---
 l-**Architecture Technique détaillée (les IPs, les VMs, o l-plan d'installation étape par étape)** soon.

| Commande | Résultat |
|---|---|
| `make demo-waf` | Injection SQL et XSS bloquées (403), requête normale en 200 |
| `make demo-zero-trust` | Pod d'un autre namespace bloqué ; pod privilégié et image `:latest` refusés |
| `make demo-trivy` | Image de l'app acceptée, image vulnérable rejetée |
| `make demo-failover` | Trafic basculé vers B en 6,3 s, base B primaire en 15,1 s, aucune donnée perdue |