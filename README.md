### Titre du Projet

> **Conception et Déploiement d’une Architecture Cloud Hybride Multi-Cluster Haute Disponibilité, Sécurisée (Zero-Trust) et Automatisée selon l’approche DevSecOps.**

*(B l-Darija : Bni o déployi wahed l-plateforme Cloud hybride fiha 2 clusters Kubernetes merboutin b VPN, m-2emna b Zero-Trust o WAF, kat-déploya automatiquement b GitOps, o ila ta7 wahed l-cluster kay-kheddem l-akhor automatiquement — o kolchi b 0 DH).*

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

### 3. Stack Technique (100% Open-Source / 0 USD)

* **Virtualisation / Cloud :** Proxmox VE / VirtualBox (ou Oracle Cloud Always Free) + Ubuntu Server 24.04 LTS.
* **Réseau & Load Balancing :** WireGuard VPN, HAProxy, MetalLB, Cert-Manager (TLS/HTTPS).
* **Orchestration & GitOps :** Kubernetes (K3s), Helm, ArgoCD.
* **Sécurité (DevSecOps & Zero-Trust) :** Nginx Ingress + ModSecurity (OWASP CRS), Linkerd (Service Mesh mTLS), HashiCorp Vault, Trivy, OPA Gatekeeper.
* **Données & Stockage :** CloudNativePG (PostgreSQL HA avec réplication asynchrone), Redis.
* **Monitoring & Logging :** kube-prometheus-stack (Prometheus + Grafana), Grafana Loki.

---

### 4. Livrables & Scénarios de Validation (Soutenance)

1. **Dépôt Git (Infrastructure & Application) :** Contenant les manifestes Kubernetes, les charts Helm et les workflows CI/CD.
2. **Démonstration d’attaque bloquée :** Simulation d'une injection SQL bloquée par le WAF et tentative d'accès non chiffré rejetée par le Service Mesh.
3. **Démonstration DevSecOps :** Rejet automatique d'une image Docker vulnérable dans le pipeline CI/CD avant son déploiement.
4. **Démonstration de Disaster Recovery (Chaos Testing) :** Arrêt brutal du cluster principal (Primary) en direct et basculement automatique du trafic et de la base de données vers le cluster secondaire (Failover) en quelques secondes sans perte de données.

---

### Nassi7a sghira bach t-presentih l-Prof :

Ila swlek l-prof *"Fin gha-t-déployi hadchi wach khassna budget ?"*, goul lih :

> *"L-architecture m-conçue bach t-khdem f AWS/GCP, walakin bach n-optimisiw les coûts (FinOps = 0 DH), ghadi n-khdem b des équivalents Cloud-Native Open-Source (K3s, CloudNativePG, Vault, Linkerd) f environnement virtualisé multi-réseaux / Oracle Cloud Free Tier, li kay-3tiw exactement nafs l-architecture o nafs l-niveau de sécurité dyal les grandes entreprises."*

 l-**Architecture Technique détaillée (les IPs, les VMs, o l-plan d'installation étape par étape)** soon.