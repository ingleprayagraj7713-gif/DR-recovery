# DR-recovery

Blue/Green disaster-recovery demo for EKS, managed by Argo CD. The Jenkins
pipeline builds and pushes the selected app image to ECR, reapplies the
selected cluster's Kubernetes manifests, and waits for its Deployment rollout.
It is a manually started recovery job; it does not switch public traffic or
change DNS.

## Argo CD

Apply the Applications from a machine with access to the Argo CD cluster:

```sh
kubectl --context green apply -f argocd/argocd.yaml
kubectl --context green apply -f argocd/argocd/dr-green.yaml
```

The Green EKS cluster hosts the central Argo CD. Both Applications track
`main` and use automated sync with pruning and self-healing. The green
Application targets the local cluster; the blue Application targets the
registered Argo CD cluster named `blue-cluster`.

To register Blue from a machine with both `green` and `blue` kubeconfig
contexts, authenticate to the Argo CD instance on Green, then add Blue:

```sh
kubectl --context green -n argocd port-forward svc/argocd-server 8080:443
argocd login localhost:8080 --username admin --insecure
argocd cluster add blue --name blue-cluster --namespace default
argocd cluster list
```

Apply the Applications to the central Green Argo CD:

```sh
kubectl --context green apply -f argocd/argocd.yaml
kubectl --context green apply -f argocd/argocd/dr-green.yaml
```

The old Blue Argo CD control plane was retired after the central `dr-blue`
Application became Synced and Healthy. The Blue workload remains running and
is now managed by the central Argo CD on Green.

## Jenkins recovery pipeline

Create a Pipeline or Multibranch Pipeline job using this repository's
`Jenkinsfile`. Run it manually and choose `green` (default), `blue`, or `both`
as the recovery target. The pipeline builds the selected app from `green/` or
`rk relecom app/`, pushes the `latest` image to the matching ECR repository,
applies that cluster's manifests, and waits up to five minutes for its
Deployment to become ready.

### Jenkins prerequisites

- An agent with Git, AWS CLI v2, Docker (including access to its daemon), and
  `kubectl` installed, plus network access to ECR and the EKS API.
- The Jenkins **Pipeline**, **Credentials Binding**, and **AWS Credentials**
  plugins.
- An AWS credential with ID `aws-jenkins`. Grant it ECR login and image push
  permissions for the `blue` and `green` repositories, `eks:DescribeCluster`
  for `blue-cluster` and `green-cluster`, and Kubernetes permissions to apply
  the manifests and restart/watch Deployments in the `default` namespace.
  Configure EKS access entries/RBAC for that IAM identity.
- ECR repositories named `blue` and `green` in account `407296935001`, region
  `us-east-1`. Create them before the first run if they do not exist.
- Argo CD installed and both Applications synced. Jenkins uses the same
  `blue-cluster`/`green-cluster`, account, region, namespace, and ECR images
  configured in `cluser.sh` and the manifests.

The manifests intentionally use the mutable `latest` tag with
`imagePullPolicy: Always`; the pipeline restarts the Deployment after pushing
the image so the selected cluster pulls the new image. To provide actual
traffic failover, configure a DNS/Route 53 or ingress/load-balancer switching
mechanism separately.
