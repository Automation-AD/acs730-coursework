# Lab 7 - Kubernetes

The Lab 4 app (Flask + gunicorn, port 8000) running on a kind cluster on my EC2 workstation.

## Versions

| Tool | Version |
|---|---|
| kubectl | v1.31.1 |
| kind | v0.24.0 |
| kubeconform | v0.8.0 |

They are pinned so my machine and CI behave the same. A kubectl that is far from the cluster version (the kind node runs v1.31.0) can give skew warnings or call APIs that don't exist.

## Why kind on EC2 and not EKS

Cost. The EKS control plane is about $0.10 an hour, roughly $73 a month, even with nothing deployed, and that is before worker nodes. My whole Learner Lab budget for the term is $50. `eks:CreateCluster` is permitted in this account, so this was a choice and not a permissions problem.

kind runs the node as a Docker container on the workstation I already have. It does need a t3.large (about $0.08 an hour), so I stop the instance when I'm not using it.

## Label selectors

A selector matches Pods by label. The Deployment uses `selector.matchLabels` to know which Pods are its own, and the Service has its own selector that decides which Pod IPs go into its endpoints. One is not copied from the other. If the Deployment's selector doesn't match its template labels, the API rejects it. If only the Service selector is wrong, the Pods look healthy but `kubectl get endpoints` shows `<none>` and curl fails.

## Rebuilding the cluster

The cluster lives in Docker, so I treat it as disposable. From the repo root:

```
./lab7/scripts/create-cluster.sh
```

It deletes any old `acs730` cluster, creates a new one from `kind-cluster.yaml`, builds and loads the image, then applies the manifests. `namespace.yaml` is applied on its own first because kubectl reads the folder in filename order and the other files would arrive before the namespace exists.

## Image and Service

- The tag is `v1`, not `latest`, so I know which build is running and can go back to it.
- `kind load docker-image` is needed because the kind node has its own image store. Before loading it, both Pods sat in `ErrImagePull` / `ImagePullBackOff`.
- The Service is `NodePort` on 30080, mapped to 127.0.0.1 on the workstation. kind has no cloud provider to create a load balancer.

## Scaling

In `evidence/week09-scaling.txt` the Deployment went from 2/2 to 4/4. The two original Pods kept running and two new ones were added. When I deleted all the Pods, new ones replaced them because the Deployment still asked for that many.

## Experiments

### LoadBalancer on kind

I changed the Service to `type: LoadBalancer` and waited two minutes. `EXTERNAL-IP` stayed `<pending>`, `describe svc` showed `Events: <none>` and there was no error. curl on 30080 still worked because the node port was still open. Nothing in kind can provision a load balancer; on EKS, AWS would have created one. I changed it back to `NodePort`.

### Changing the ConfigMap

I set `LOG_LEVEL` to `debug` and applied it. After a minute the running Pod still printed `info` and no Pods had restarted. After `kubectl rollout restart` it printed `debug`. Environment variables from a ConfigMap are only read when a container starts, so a deploy that only edits the ConfigMap can succeed and change nothing. I set it back to `info`.
