# DR-recovery

Blue/Green disaster recovery for two Amazon EKS clusters in `us-east-1`.
Argo CD manages both clusters from one control plane, Jenkins provides a
manual recovery deployment pipeline, and Route 53 handles DNS failover.

## Current architecture

- The central Argo CD installation runs on `green-cluster`.
- The `dr-green` Application deploys `clusergreen-eks/` to the local Green
  cluster.
- The `dr-blue` Application deploys `cluserblue-eks/` to the registered
  `blue-cluster`.
- Both Applications track `main` and use automated sync, pruning, and
  self-healing.
- The old Argo CD installation on Blue was retired after the central
  Application was verified healthy.
- Jenkins builds and pushes images and rolls out the selected cluster.
  Jenkins does not change DNS.
- Route 53 failover records route `www.riderprince.store` to Blue (Primary)
  or Green (Secondary) based on health checks.

## Argo CD

Apply the Applications to the central Green Argo CD:

```sh
kubectl --context green apply -f argocd/argocd.yaml
kubectl --context green apply -f argocd/argocd/dr-green.yaml
```

To register Blue from a machine with both `green` and `blue` kubeconfig
contexts, authenticate to the Argo CD instance running on Green, then add
Blue:

```sh
kubectl --context green -n argocd port-forward svc/argocd-server 8443:443
argocd login localhost:8443 --username admin --insecure
argocd cluster add blue --name blue-cluster --namespace default
argocd cluster list
```

The Argo CD server is a ClusterIP service. The UI is available locally at
`https://localhost:8443` while the port-forward command is running.

Check Application health:

```sh
kubectl --context green get applications.argoproj.io -n argocd
kubectl --context blue get deployment dr-blue -n default
kubectl --context green get deployment dr-green -n default
```

Expected state is `Synced` and `Healthy` for both Applications, with two
available replicas in each cluster.

## Route 53 DNS and failover

The public hosted zone is `riderprince.store`; its nameservers are delegated
from GoDaddy to Route 53. The `www.riderprince.store` record is an `A` Alias
with Failover routing:

- Blue is the Primary target.
- Green is the Secondary target.
- Both records use their matching HTTP health check and evaluate ELB target
  health.
- Health checks use each load balancer DNS name, HTTP port `80`, path `/`,
  a 30-second interval, and a failure threshold of three.

Do not use the load balancers' resolved IP addresses in DNS records; those
addresses can change. Use the ELB Alias targets and health-check DNS names.

The apex `riderprince.store` currently has no A record; use
`www.riderprince.store`. The services currently support HTTP on port 80 only.
HTTPS requires a TLS-enabled ingress or load balancer and an ACM certificate.

The GoDaddy zone previously contained an SPF TXT record
(`v=spf1 include:secureserver.net ~all`). If GoDaddy email is still used,
restore the SPF record in Route 53 and verify any MX, DKIM, and DMARC records
before relying on email delivery.

Verify DNS and the active site:

```sh
dig +short www.riderprince.store
curl -i http://www.riderprince.store
```

Both health checks being healthy means Blue remains active; it does not prove
that a failover has occurred. Test failover on a separate test record with a
test-only Blue health check that returns an unhealthy response. Do not
intentionally fail the production Blue health check to test DNS routing.
Route 53 health-check and DNS-cache delays mean failover is not instantaneous.

## Jenkins recovery pipeline

Create a Pipeline or Multibranch Pipeline job using this repository's
`Jenkinsfile`. Run it manually and choose `green` (default), `blue`, or
`both`. The pipeline builds the selected app from `green/` or
`rk relecom app/`, pushes the commit-tagged and `latest` images to ECR,
applies that cluster's manifests, restarts the Deployment, and waits up to
five minutes for rollout completion.

### Jenkins prerequisites

- An agent with Git, AWS CLI v2, Docker (including access to its daemon), and
  `kubectl`, plus network access to ECR and both EKS APIs.
- Jenkins **Pipeline**, **Credentials Binding**, and **AWS Credentials**
  plugins.
- An AWS credential with ID `aws-jenkins`. Grant ECR login and image-push
  permissions for the `blue` and `green` repositories, `eks:DescribeCluster`
  for `blue-cluster` and `green-cluster`, and Kubernetes permissions to apply
  manifests and restart/watch Deployments in the `default` namespace.
- ECR repositories `blue` and `green` in account `407296935001`, region
  `us-east-1`.

Configure EKS access entries/RBAC for the Jenkins IAM identity. Create the
ECR repositories before the first pipeline run if they do not exist.
