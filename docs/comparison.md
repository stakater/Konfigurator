# Does Konfigurator need to exist? Alternatives, honestly compared

Checked 2026-11-28 against each project's repository, release page or documentation
(GitHub REST API for commit/release dates). Anything we could not confirm is marked
*unverified*. This page replaces the 2018 "vs kubegen" and "vs konfd" notes.

## The short answer

1. **No maintained, general-purpose equivalent exists.** Nothing else today renders a Go
   template over live Pods, Services and Ingresses into a ConfigMap/Secret and mounts it.
   The projects that did (kubegen, konfd, kube-template, cnck) are gone, archived or
   dormant. The one living relative, kube-gen, writes files inside your image.
2. **The flagship use case has been solved natively.** For per-application log parsing,
   the CNCF Logging operator and the Fluent Operator give app teams a namespaced CRD that
   the operator renders, validates and hot-reloads. Use those for logs, not this.
3. **The remaining niche is real:** off-the-shelf software that reads a **static config
   file**, has **no Kubernetes-native config path** (no CRD-driven operator, no built-in
   discovery), and whose **image you can't or won't change**. nginx OSS/HAProxy upstream
   lists outside an ingress controller, Prometheus/Alertmanager `static_configs`, legacy
   agents, and glue where a bespoke controller is overkill.
4. **Closest substitute without writing code: kro** (Kubernetes SIG, v1alpha1). Closest
   with code: shell-operator or Metacontroller, or your own controller at roughly a week
   plus permanent ownership.

## 1. Direct equivalents: template a config from cluster or discovery state

| Tool | Inputs | Output | Image change / sidecar | Trigger | Status (evidence) |
|---|---|---|---|---|---|
| **Konfigurator** | Pods, Services, Ingresses | ConfigMap or Secret, auto-mounted | **No** | Timer (`updateFrequency`, default 2 min); event-driven is roadmap H.5 | this repo |
| [kube-gen](https://github.com/kylemcc/kube-gen) | Pods, Services, Endpoints | File in container, pre/post commands | **Yes**: binary in image or sidecar | **Event-driven** with debounce | v0.5.1, 2025-01; 65 stars; BSD-3 |
| [konfd](https://github.com/kelseyhightower/konfd) | ConfigMaps and Secrets only | ConfigMap | No (own ReplicaSet) | Poll, 1 min | last commit 2017-08; **no release ever**; Apache-2.0 |
| kubegen (`stakater/kubegen`) | *unverified* | file | yes, per our 2018 note | *unverified* | **repo returns 404**, no archive snapshot |
| [kube-template](https://github.com/3cky/kube-template) | pods, services, endpoints, nodes, configmaps, secrets + Sprig | File + command | yes | Poll, 15 s | **archived 2025-05**; last commit 2020 |
| [cnck](https://github.com/tliron/cnck) | Any kind via JS `k8s.select(...)` | Rendered key in the same ConfigMap; recommends Reloader | No | Refresh annotation | last commit 2023-07; 5 stars |
| [jinja-template-operator](https://github.com/guided-traffic/jinja-template-operator) | ConfigMaps, Secrets, DNS lookups (**not** Pods/Services/Ingresses) | ConfigMap, Secret, manifests | No | Event | v1.6.25, 2026-10 |
| [k8s-sidecar](https://github.com/kiwigrid/k8s-sidecar) | Labelled ConfigMaps/Secrets | Files in a shared volume + reload hook; **no templating** | Sidecar | Watch | 2.14.3, 2026-11; 770 stars; MIT |
| [consul-template](https://github.com/hashicorp/consul-template), [confd](https://github.com/kelseyhightower/confd), [docker-gen](https://github.com/nginx-proxy/docker-gen) | Consul/Vault/Nomad; etcd/Consul/Redis/…; Docker API. **None read the Kubernetes API** | Files + reload command | Sidecar or in image | Watch / events | all active except confd (last release 2018, commits to 2023) |

**Where Konfigurator is better:** no image change, output is a Kubernetes object (so
Reloader, RBAC, audit and GitOps diffing apply), many files per template, Ingresses, a
validation webhook. **Where the field is better:** kube-gen and docker-gen react to events
with debounce where Konfigurator renders on a timer (H.5 closes this); k8s-sidecar is the
right tool when the config already exists as ConfigMaps and only needs delivering as files.
Pair k8s-sidecar with Konfigurator rather than compare them.

## 2. General engines that could do the job

| Engine | Can it? | You write | Trigger | Downside vs a purpose-built operator | Status (evidence) |
|---|---|---|---|---|---|
| [kro](https://kro.run) ResourceGraphDefinition | **Yes, closest.** `externalRef` with a label selector exposes a watched collection of existing objects; CEL can fill ConfigMap `data` | YAML + CEL, plus an RGD and an instance | **Event** (informers) | **v1alpha1 API**; multi-line config files as CEL `map`/`join` one-liners instead of Go templates | v0.10.0, 2026-11; SIG Cloud Provider subproject |
| [Kyverno](https://kyverno.io) `generate` + `apiCall`, or `GeneratingPolicy` (CEL) | **Partially.** Fires on admission of a trigger and can render from an API list; whether the output is **re-rendered when a different pod in the list appears or disappears is not documented** | YAML + JMESPath / CEL | Admission event + background | Staleness semantics unproven for this use; an admission engine bent into a renderer | v1.20.0, 2026-11; CNCF Graduated |
| [Crossplane](https://docs.crossplane.io) `function-go-templating` + required resources | **Partially.** Compositions can observe other objects and compose a ConfigMap with Go templates | XRD + Composition + XR + Go template | Reconcile loop; watching arbitrary required resources *unverified* | Heavy platform for one ConfigMap; not event-driven on pods | v2.5.0, 2026-11; CNCF Graduated |
| [Metacontroller](https://metacontroller.github.io/metacontroller/) DecoratorController | **Yes, but you code it**: a sync webhook in any language | Real code + a service to host it | Event + resync | Attachments are per target; aggregating many pods into one ConfigMap is awkward | v4.17.12, 2026-11 |
| [shell-operator](https://github.com/flant/shell-operator) | **Yes, but you script it**: hook gets snapshots of all matching objects | Bash/Python + jq + `kubectl apply` | Event (watch) | No templating engine; idempotency, RBAC and tests are on you | v1.21.5, 2026-11 |
| Argo CD ApplicationSet, Helm, Kustomize | **No**: deploy-time only. Helm `lookup` reads pods only at install/upgrade | | | Not continuous | CNCF Graduated |
| Your own controller (kubebuilder) | **Yes** | Go, ~600–1,000 lines + tests | Event | 3–7 engineer-days to first release and **permanent ownership** (CRD, RBAC, chart, CI, security updates), which is what Konfigurator amortises | |

## 3. The use case that no longer needs templating: log parsing

Konfigurator's canonical example renders per-application fluentd `<filter>` blocks from a
regex that each app supplies in a pod annotation. Modern tooling makes that unnecessary,
and the one thing it does that nobody else does (executing a regex supplied by a pod)
is a liability, not a feature: regex injection, ReDoS, no validation.

| Tool | Per-pod parser | Multiline per app | New app's format needs config regen + restart? | Status |
|---|---|---|---|---|
| [Logging operator](https://kube-logging.dev) (kube-logging) | **Yes, as a namespaced `Flow` CRD** | **Yes** (`concat` filter) | **No action by the app team**: the operator renders fluentd config, validates it with a configcheck pod, reloads | 6.9.0, 2026-09; CNCF Sandbox |
| [Fluent Operator](https://github.com/fluent/fluent-operator) | **Yes, as namespaced `Filter`/`Parser` CRDs** | Yes | **No**: operator builds the Secret and restarts Fluent Bit | v3.11.0, 2026-10 |
| [Fluent Bit](https://docs.fluentbit.io) `fluentbit.io/parser` annotation | Yes, from **pre-registered** parsers | No per-pod multiline | Regen yes, restart **no** (hot reload) | v5.2.1, 2026-11; CNCF Graduated |
| fluentd (kubernetes_metadata + concat) | No: static `<filter>` blocks, which is what Konfigurator renders | No | Regen yes, restart no (SIGHUP) | v1.20.1, 2026-10; CNCF Graduated |
| Vector, OTel Collector, Grafana Alloy | No annotation-driven parsing; routing is static config | Static | Yes | all active |

**Verdict for a new platform:** use the Logging operator or Fluent Operator for per-app log
parsing. The [fluentd walkthrough](../examples/parsing-multiline-logs-with-fluentd.md) is
kept as the historical example of the mechanics, not as the recommended way to parse logs.

For the proxy/gateway case: wherever the software has a Kubernetes provider (Traefik,
Envoy xDS, any ingress controller, Gateway API implementations), native discovery wins.
Konfigurator is for the software that only reads a file.

## When to use Konfigurator, in one table

| Use it when | Use something else when |
|---|---|
| The software reads a **config file** that depends on other workloads, and has **no Kubernetes-native config path** | The software has native discovery or a CRD-driven operator (logging operators, ingress controllers, Prometheus `kubernetes_sd`) |
| You **can't change the image** (vendor software, legacy agents, shared platform tooling) | You own the app and can call the API from inside it |
| The config must be a **Kubernetes object** (Reloader, RBAC, audit, GitOps diffing) | A deploy-time value is enough: Helm/Kustomize |
| Minutes of lag are acceptable | You need sub-second reaction to pod churn |
| Inputs are Pods, Services or Ingresses | You need other kinds, or data from outside the cluster: kro, shell-operator, or a controller |

## What this means for the roadmap

- **H.5** (event-driven rendering with debounce) is the one gap the living competition
  (kube-gen, docker-gen, kro) has already closed; it moves up.
- The pitch, README and vision lead with "config renderer for off-the-shelf software without a
  Kubernetes-native config path", not with log parsing.
- Executing annotation-supplied regexes is documented as an anti-pattern, not promoted.
