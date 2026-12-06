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
- The Service is `NodePort` on 30080, mapped to 127.0.0.1 on the workstation. kind has no cloud provider, so `type: LoadBalancer` just stays `<pending>` with no error.

## Scaling

In `evidence/week09-scaling.txt` the Deployment went from 2/2 to 4/4. The two original Pods kept running and two new ones were added. When I deleted all the Pods, new ones replaced them because the Deployment still asked for that many.

## Why a GitHub-hosted runner can't reach the cluster

A GitHub-hosted runner is a fresh VM in GitHub's network. My kind API server listens on 127.0.0.1 inside Docker on the EC2 workstation. It has no public address and no DNS name, and the security group only lets SSH in from my IP. There is no path from GitHub to it, so no token or secret would help: nothing is refusing the connection, there is just nothing to connect to. The self-hosted runner works because it sits next to the cluster and asks GitHub for jobs over an outbound connection. `lab7-ci.yml` is fine on `ubuntu-latest` because it only reads the YAML files.

## Self-hosted runner risk

A self-hosted runner runs whatever the workflow in the triggering commit says, on my machine, as my user, with the instance profile and the kubeconfig. This repo is public, so a `pull_request` trigger would let a stranger's fork run code on my workstation.

What I did about it:
- `lab7-deploy.yml` runs on push to `main` (plus manual dispatch) and never on `pull_request`.
- Fork pull request workflows need approval for all external contributors.
- The deploy uses the `lab7-deployer` ServiceAccount, not cluster-admin.
- I removed the runner when the lab was done.

Residual risk: anyone who can push to `main`, including someone who steals my GitHub login, can still run any command on the workstation as `acs730-user`, which has sudo, the docker group and the LabRole instance profile. The steps above limit who can trigger a job, not what a job can do. What would actually reduce it is running the runner on a separate throwaway machine (ideally ephemeral, one job each) with no sudo and no useful IAM role.

## What the deployer can do

From `evidence/week10-auth-can-i.txt`:

| Question | Answer |
|---|---|
| patch deployments in lab7 | yes |
| delete deployments in lab7 | no |
| read secrets in lab7 | no |
| create namespaces | no |
| delete nodes | no |

It can write ConfigMaps because changing config is part of a deploy. It can't read Secrets because that would hand the pipeline every credential in the namespace. The Pods still get `APP_TOKEN` because the kubelet resolves the `secretKeyRef` on the node, not the account that applied the Deployment. This is not airtight: an account that can change a Deployment could run a container that prints the secret into its logs.

## Why rollout status is its own step

`kubectl set image` succeeds as soon as the API server accepts the change, even if no Pod ever starts. `kubectl rollout status --timeout=120s` waits for the new Pods to be ready and exits non-zero if they aren't, which fails the job. Without it the broken deploy would have been green, and the smoke test would have passed too because the old Pods were still answering.

## Rollback

I changed the probe path to `/not-a-real-path` (the sed changed the readiness and liveness probes, so the new Pod also kept restarting). The rollout step timed out after 120 seconds and the run went red (`evidence/week10-deploy-red.txt`). The old Pods kept serving the whole time.

A plain `kubectl rollout undo` did not fix it. The workflow runs `apply` and then `set image`, so each deploy makes two revisions, and the previous one was `v1` with the broken probe. I checked `kubectl rollout history --revision=N` and used `kubectl rollout undo --to-revision=6`, the last good build. That brought the Deployment back to 2/2 with `/healthz`.

The undo only changed the cluster. `main` still had the bad path, so the next deploy would have broken it again. I committed the fix and the next run was green. A rollback without a commit is just a countdown.

## Changes from the handout

- My workstation user is `acs730-user`, not `ec2-user`, so the runner service and the `KUBECONFIG` path use that.
- `installdependencies.sh` does not recognise Amazon Linux 2023, so I installed `libicu` with `dnf`.
- `rollout undo` needed `--to-revision` (see Rollback).
- In the mint script the "no" checks end in `|| true`, because `kubectl auth can-i` exits 1 on "no" and `set -e` would stop the script at the first one.

## Experiments

### Killing Pods

Prediction: with 2 replicas, deleting one Pod fails no requests (maybe one or two). With 1 replica, requests fail for about 5-10 seconds until the new Pod is Ready.

I ran a curl loop on `/healthz` for 30 seconds and deleted a Pod partway through. With 2 replicas 1 request failed out of 141. With 1 replica 11 failed out of 138, over about 3 seconds, so the gap was shorter than I expected. With 2 replicas the Service keeps sending traffic to the other Pod. With 1 there is nothing to send it to until the replacement passes its readiness probe, which is why a single replica is not enough.

### Pull policy Always

Prediction: with `imagePullPolicy: Always` the new Pod goes to `ErrImagePull` even though the image is on the node, and the old Pods keep serving.

That is what happened. The new Pod sat in `ImagePullBackOff` while both old Pods stayed Running and curl still answered. `Always` makes the kubelet check a registry first, and this image isn't in one. A `latest` tag would do the same because its default pull policy is `Always`. I applied the original file again to undo it.
