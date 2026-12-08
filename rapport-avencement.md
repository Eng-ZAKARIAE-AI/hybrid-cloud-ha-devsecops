# Rapport d'avancement — hybrid-cloud-ha-devsecops

> **Périmètre de l'analyse :** état du code et des configurations présents dans le dépôt, sans extrapolation à une infrastructure non fournie. Les pourcentages ci-dessous sont des estimations de couverture fonctionnelle par rapport aux objectifs du `README.md`, et non des mesures de disponibilité ou des résultats d'exécution. Ils ne certifient pas que les scénarios ont été rejoués dans l'environnement de l'analyse.

## 1. Résumé exécutif & taux d'avancement global

Le dépôt contient un **MVP local cohérent et démontrable sur une machine Docker** : des scripts créent deux clusters K3s via k3d, déploient l'application et CloudNativePG, configurent HAProxy en actif/secours et exposent un WAF ModSecurity. Des manifestes appliquent des politiques d'admission et des règles réseau, tandis que GitHub Actions vérifie le code, les manifestes, les scripts et l'image.

Ce MVP n'est pas encore l'architecture hybride de production décrite dans le README. Les deux sites sont des clusters k3d sur un réseau Docker partagé, et non deux sites reliés par VPN. La promotion de la base est déclenchée par un script, aucune procédure de failback n'est présente, et GitOps ainsi que l'observabilité centralisée ne sont pas implémentés.

**Estimation globale : environ 42 % de couverture de l'architecture cible.** Cette estimation est la moyenne indicative, à poids égal, des six lignes de couverture ci-dessous ; elle récompense la présence de démonstrateurs fonctionnels, mais pas leur équivalence à une solution de production.

| Couche | Avancement estimé | Lecture rapide |
|---|---:|---|
| L0 — Réseau / IaC | **20 %** | Réseau Docker local ; pas de VPN ni de provisioning IaC |
| L1/L2 — Orchestration & HA | **60 %** | Deux clusters K3s, équilibrage actif/secours et réplication ; bascule DB manuelle, pas de failback |
| L3 — Sécurité Zero-Trust & Edge | **50 %** | WAF, admission et contrôles réseau présents ; pas de service mesh ni de coffre de secrets |
| L4 — DevSecOps & GitOps | **55 %** | CI et gates de scan présents ; pas de CD/GitOps ni de déploiement automatisé |
| L5 — Observabilité | **0 %** | Pas de stack Prometheus, Grafana ou Loki dans le dépôt |
| Application & tests | **65 %** | API et tests unitaires présents ; couverture et tests d'intégration limités |

## 2. Tableau comparatif (cible vs implémenté)

| Couche | Architecture cible (README) | Statut | Implémentation observée / outils | Fichiers pertinents |
|---|---|---|---|---|
| **L0 — Réseau / IaC** | Deux sites isolés, lien WireGuard chiffré, infrastructure provisionnée par Terraform/Ansible. | 🟡 Partiel / Simulé MVP | Un réseau Docker `hybrid-cloud` en `172.28.0.0/16` relie les clusters k3d ; l'endpoint PostgreSQL du site A est publié en NodePort et le script crée un `EndpointSlice` sur le site B. C'est une simulation locale, pas un VPN ni une infrastructure multi-cloud. | `scripts/lib.sh`, `scripts/up.sh`, `deploy/site-a/postgres.yaml`, `deploy/site-b/postgres.yaml` |
| **L1/L2 — Orchestration & HA** | Deux clusters K3s, répartition de charge, failover/DR, PostgreSQL primaire/réplique et continuité de service. | 🟡 Partiel / Simulé MVP | Deux clusters k3d sont créés sur une seule machine. HAProxy envoie le trafic au site A et utilise B en `backup`, avec des health checks. CloudNativePG est déployé en primaire/réplique ; la démonstration tue les nœuds A et le script promeut ensuite B. Il n'y a pas de déclenchement automatique de promotion ni de failback. | `scripts/up.sh`, `scripts/failover.sh`, `scripts/demo-failover.sh`, `edge/haproxy/haproxy.cfg`, `deploy/site-a/postgres.yaml`, `deploy/site-b/postgres.yaml` |
| **L3 — Sécurité Zero-Trust & Edge** | WAF, mTLS inter-services via Linkerd/Istio, politiques réseau, secrets centralisés dans Vault. | 🟡 Partiel / Simulé MVP | Edge Nginx/ModSecurity CRS en conteneur, NetworkPolicies d'ingress, Pod Security `restricted` et ValidatingAdmissionPolicy natif. Le site B reçoit des références de certificats pour la réplication PostgreSQL. Aucun Linkerd/Istio ni Vault ; les NetworkPolicies ne mettent pas en place un default-deny egress. | `edge/docker-compose.yml`, `edge/haproxy/haproxy.cfg`, `deploy/base/networkpolicies.yaml`, `deploy/base/namespace.yaml`, `deploy/policies/admission-policy.yaml`, `scripts/up.sh` |
| **L4 — DevSecOps & GitOps** | Scan Trivy, conformité OPA Gatekeeper, déploiement déclaratif via ArgoCD. | 🟡 Partiel / Simulé MVP | GitHub Actions exécute ruff, pytest, kubeconform, ShellCheck et Trivy (configuration et image, HIGH/CRITICAL). Les actions sont référencées par SHA. La politique est une ValidatingAdmissionPolicy Kubernetes, pas Gatekeeper. Le workflow ne publie pas l'image et ne déploie pas l'application ; aucun ArgoCD n'est présent. | `.github/workflows/ci.yml`, `deploy/policies/admission-policy.yaml`, `scripts/demo-trivy.sh`, `Makefile` |
| **L5 — Observabilité** | Prometheus, Grafana, Loki, alertes et journaux centralisés pour les deux clusters. | ❌ Non implémenté | HAProxy expose une page de statistiques locale, mais aucune pile de métriques, d'alerting ou de logs centralisés n'est configurée. | `edge/haproxy/haproxy.cfg` (statistiques HAProxy uniquement) |
| **Application & tests** | Application exploitable par les scénarios multi-sites, avec santé et validation du comportement. | 🟡 Partiel / Simulé MVP | API FastAPI avec endpoints `/`, `/healthz`, `/readyz` et `/api/items`, accès PostgreSQL via pool et rôle DB exposé. Deux tests unitaires couvrent la santé sans DB et le rejet d'un nom vide. Le déploiement configure les probes de vie et de disponibilité sur `/healthz`, pas `/readyz`. | `app/main.py`, `app/tests/test_main.py`, `app/Dockerfile`, `deploy/base/app.yaml`, `app/pyproject.toml` |

## 3. Analyse détaillée des composants réalisés

### Démarrage, orchestration locale et nettoyage

- `Makefile` fournit les commandes `up`, `down`, `status`, `validate`, `test` et les quatre démonstrations, plus `demo-all`.
- `scripts/up.sh` vérifie Docker/k3d/kubectl, crée le réseau Docker s'il manque, puis crée les deux clusters k3d et y importe l'image de l'application.
- Le script installe CloudNativePG depuis la release référencée par `CNPG_VERSION`, applique les politiques et déploie le site A avant le site B.
- `scripts/down.sh` supprime les conteneurs edge, les clusters et le réseau Docker.
- `scripts/lib.sh` centralise les paramètres, les commandes d'accès aux clusters et l'attente de disponibilité de PostgreSQL.

Ces opérations automatisent le laboratoire local ; elles ne provisionnent ni VM ni infrastructure cloud. La dépendance à des outils présents sur la machine et à la disponibilité de l'URL de release CNPG demeure.

### Edge : ModSecurity et HAProxy

- `edge/docker-compose.yml` démarre un conteneur `owasp/modsecurity-crs` (Nginx + OWASP CRS) en frontal, puis HAProxy.
- Le WAF est configuré en mode de blocage (`MODSEC_RULE_ENGINE: "On"`), et les journaux d'audit vont vers stdout.
- `edge/haproxy/haproxy.cfg` vérifie `/healthz` sur les backends : `site-a` est actif et `site-b` est déclaré `backup`. La page `/stats` est exposée sur le port 8404.
- `scripts/demo-waf.sh` teste une requête légitime ainsi que des entrées SQLi et XSS, en attendant respectivement les réponses 200 et 403.

La configuration démontre une protection edge locale ; elle ne fournit pas à elle seule une protection DDoS, une terminaison TLS/HTTPS, ni une redondance de l'edge.

### Kubernetes, données et bascule

- `deploy/base/app.yaml` déclare deux réplicas applicatifs, un Service et un Ingress. Le conteneur s'exécute sans privilèges, avec système de fichiers en lecture seule, capabilities supprimées et ressources bornées.
- `deploy/site-a/postgres.yaml` définit un cluster CloudNativePG à une instance et un Service NodePort pour la réplication inter-sites simulée.
- `deploy/site-b/postgres.yaml` configure le cluster de secours en réplica depuis le site A et des références aux certificats/CA avec `sslmode: verify-ca`.
- `scripts/up.sh` extrait les certificats vers `/tmp`, les installe comme secrets dans le site B, puis crée un `EndpointSlice` vers le nœud du site A.
- `scripts/demo-failover.sh` écrit une donnée, vérifie sa réplication, tue tous les nœuds du site A, attend le passage du trafic vers B, puis appelle `scripts/failover.sh` pour promouvoir le cluster B.
- La promotion est donc **un geste explicite du script de démonstration/runbook**, et non un mécanisme automatique déclenché par la panne. La promotion d'un réplica ne constitue pas un failback vers A.

### Contrôles de sécurité et démonstrations

- `deploy/base/namespace.yaml` active l'étiquette Pod Security `restricted`.
- `deploy/base/networkpolicies.yaml` refuse l'ingress par défaut dans le namespace puis autorise explicitement le contrôleur Traefik vers l'application, l'application vers PostgreSQL et les flux nécessaires à CNPG. Il n'y a pas de politique `Egress` default-deny.
- `deploy/policies/admission-policy.yaml` refuse les conteneurs privilégiés et les images avec tag `:latest` dans les namespaces portant l'étiquette prévue.
- `scripts/demo-zero-trust.sh` teste les accès depuis un pod dans le namespace `default`, puis tente de créer des workloads non conformes dans le namespace protégé.
- Le code configure des certificats et une validation CA pour la réplication PostgreSQL. Le dépôt ne contient pas de test indépendant démontrant l'authentification mutuelle effective, et ce mécanisme ne remplace pas un service mesh mTLS entre les pods applicatifs.

### CI et application

- `.github/workflows/ci.yml` se déclenche sur les push vers `main` et les pull requests. Les permissions déclarées sont limitées à `contents: read`.
- Le job applicatif installe les dépendances de développement puis lance ruff, le formatage et pytest.
- Le job manifests valide les overlays Kustomize et les politiques avec kubeconform, vérifie les scripts avec ShellCheck et échoue au scan Trivy IaC sur les sévérités HIGH/CRITICAL.
- Le job image construit `app/Dockerfile` et bloque les vulnérabilités HIGH/CRITICAL corrigibles avec Trivy.
- `app/main.py` implémente la logique d'API et les appels PostgreSQL paramétrés. `/readyz` vérifie la connexion DB ; `/healthz` ne la vérifie pas. Les tests de `app/tests/test_main.py` sont des tests unitaires minimaux et ne couvrent pas les scénarios de base de données, de bascule ou de réseau.

## 4. Écarts & chantiers restants (reste à faire / hors MVP)

### Passer du laboratoire à l'architecture cible

1. **Réseau et infrastructure réels (L0)** : définir les deux environnements/VM, le plan d'adressage, le routage, les règles de pare-feu, puis automatiser leur création avec Terraform et leur configuration avec Ansible. Remplacer le réseau Docker partagé par WireGuard, avec gestion et rotation des clés.
2. **Résilience de la plateforme (L1/L2)** : définir les topologies de clusters et de stockage pour chaque site, les critères de quorum et les objectifs RPO/RTO. Ajouter une promotion contrôlée/automatisée avec garde-fous contre le split-brain, des timeouts aux boucles de démonstration, une procédure de retour en service et un failback documenté/testé.
3. **Sécurité Zero-Trust complète (L3)** : introduire Linkerd ou Istio si le mTLS inter-services est requis, centraliser les secrets dans Vault et supprimer leur transit par fichiers temporaires, décider explicitement de la politique egress, et formaliser l'émission/rotation des certificats. Évaluer TLS public, cert-manager et exposition edge en fonction du déploiement visé.
4. **Livraison continue et gouvernance (L4)** : ajouter un dépôt/promotion d'image et une stratégie de tags immuables, puis un déploiement GitOps (ArgoCD) avec séparation des environnements, approbation et retour arrière. Si Gatekeeper est une exigence de cible, remplacer ou compléter la ValidatingAdmissionPolicy avec ses tests de conformité.
5. **Observabilité (L5)** : déployer Prometheus, Grafana et Loki (ou une alternative documentée), instrumenter application/cluster/edge, définir tableaux de bord, rétention, alertes et collecte des journaux, puis vérifier leur disponibilité en cas de perte d'un site.
6. **Application et validation** : élargir les tests DB/API, ajouter des tests d'intégration des manifestes et des scénarios de réplication/failover/failback, et décider si la readiness doit utiliser `/readyz` plutôt que `/healthz`.

### Briques nommées dans le README mais absentes du dépôt

WireGuard, Terraform, Ansible, Linkerd/Istio, HashiCorp Vault, ArgoCD, OPA Gatekeeper, Prometheus, Grafana, Loki, MetalLB, cert-manager et Redis ne sont pas représentés par des manifests, charts, scripts ou workflow dans l'arborescence inspectée. Leur mention dans la cible ou la liste « hors périmètre » ne signifie pas qu'ils sont opérationnels.

## 5. Audit rapide & recommandations techniques

### Points d'attention constatés dans le code

- **Secrets temporaires** — `scripts/up.sh` écrit la clé privée de réplication sous `/tmp/site-a-repl.key` puis ne la supprime qu'après les commandes de copie. Il n'y a pas de trap de nettoyage en cas d'échec ; les permissions effectives dépendent de l'umask de l'environnement. Réduire l'exposition, imposer des permissions strictes, garantir le nettoyage avec un trap et migrer vers Vault avant un usage hors laboratoire.
- **Failover non autonome et attentes sans borne** — `scripts/failover.sh` ne fait qu'un patch de promotion ; `scripts/demo-failover.sh` attend le changement de site et de rôle avec des boucles sans timeout explicite. Ajouter des délais maximaux, une sortie diagnostique et une procédure de récupération ; ne pas présenter cette séquence comme un failover DB automatique.
- **Health check de readiness** — `/readyz` retourne 503 lorsque la base est indisponible, mais `deploy/base/app.yaml` configure la readinessProbe sur `/healthz`, qui ne teste que l'application. En conséquence, Kubernetes peut garder un pod déclaré prêt quand la base n'est pas accessible. Vérifier l'intention et, si la disponibilité DB doit gouverner le trafic, basculer la readinessProbe vers `/readyz` en tenant compte du fait que les réplicas DB peuvent être en lecture seule.
- **Périmètre NetworkPolicy** — `default-deny-ingress` ne bloque que l'ingress ; aucun `policyTypes: ["Egress"]` n'est défini. Le « default-deny » annoncé doit donc être compris comme un défaut d'ingress dans ce namespace, pas comme un isolement réseau complet.
- **Protection de `main`** — le workflow s'exécute sur les push `main` et PR, mais aucun réglage de protection de branche, statut obligatoire, règle d'approbation ou règle d'environnement n'est fourni par le dépôt. Ces garanties sont à configurer et vérifier dans les paramètres GitHub ; le YAML seul ne les établit pas.
- **Gate Trivy** — le scan de l'image CI ignore les vulnérabilités non corrigées (`ignore-unfixed: true`) et cible HIGH/CRITICAL. Ce choix est explicite, mais doit être documenté comme politique d'acceptation et réévalué périodiquement. Le pipeline ne publie ni ne déploie cette image.
- **Vérification des scénarios** — les scripts de démonstration sont des preuves exécutables, pas des résultats de CI : le workflow ne lance pas `demo-waf`, `demo-zero-trust` ou `demo-failover`. Les durées et résultats cités à la fin du README ne sont pas validés par le code du pipeline.
- **Nettoyage** — `scripts/down.sh` ignore explicitement les erreurs lors de la suppression de l'edge, des clusters et du réseau (`|| true`). C'est utile pour rendre le nettoyage répétable, mais peut masquer une suppression incomplète ; afficher un bilan des ressources restantes.

### Plan d'action priorisé

| Priorité | Action | Critère de sortie |
|---|---|---|
| **P0 — fiabiliser le MVP** | Ajouter timeouts et diagnostics aux scénarios, sécuriser le cycle de vie des certificats temporaires, décider du endpoint de readiness et clarifier la portée des NetworkPolicies. | Échecs bornés et diagnostiquables ; aucun fichier clé résiduel après erreur ; disponibilité cohérente avec l'état DB. |
| **P1 — gouvernance de livraison** | Configurer les règles de protection de `main`, définir la politique Trivy, conserver et promouvoir des images immuables, automatiser des tests d'intégration non destructifs. | Merge bloqué si les checks requis échouent ; image traçable entre scan et déploiement. |
| **P2 — environnement hybride** | Spécifier les sites, le VPN et les flux ; provisionner avec Terraform/Ansible ; documenter clés, sauvegardes et récupération. | Déploiement reproductible sur deux environnements distincts sans réseau Docker partagé. |
| **P3 — production et exploitation** | Introduire GitOps, coffre de secrets, mTLS de service, observabilité/alertes, puis automatiser prudemment promotion et failback. | Déploiement auditable, secrets rotatables, métriques/logs exploitables et exercice DR/failback mesuré. |

## Base documentaire examinée

L'analyse s'appuie sur `README.md`, `Makefile`, `.github/workflows/ci.yml`, les ressources sous `deploy/`, les configurations sous `edge/`, le code et les tests sous `app/`, ainsi que les scripts sous `scripts/`. Elle inclut également les fichiers racine `.gitignore` et `.shellcheckrc` et l'image de démonstration `demo/vulnerable-image/Dockerfile`.
