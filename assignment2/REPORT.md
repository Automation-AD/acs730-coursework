# Assignment 2 - Configuration management and golden AMI

## 1. Introduction

The goal of this assignment is to reach the same end state, an nginx web server on Amazon Linux 2023, in two different ways and then compare them using my own measurements. In the first way, Terraform launches a plain instance and Ansible configures it after it boots. In the second way, Packer runs the same Ansible role ahead of time and saves the result as a golden AMI, so a new instance needs no configuration at launch.

I used one role for both paths so there is only one definition of the web server and the comparison is fair. Ansible finds the instances with the `amazon.aws.aws_ec2` dynamic inventory, so no host list is written by hand. The role is also run by a GitHub Actions workflow immediately after `terraform apply`. This report explains the inventory, the role, the idempotency proof, how the runner reaches the instances, the AMI build, the two boot-to-ready times, and which approach I would use for teams that deploy at very different rates.

## 2. Layout

| Path | Purpose |
|---|---|
| `terraform/` | security group (port 80 only), web instances, optional golden instance. Values are in `terraform.tfvars` |
| `ansible/inventory/a2.aws_ec2.yml` | dynamic inventory |
| `ansible/roles/webserver/` | role made with `ansible-galaxy init` |
| `ansible/site.yml` | thin play that calls the role |
| `packer/web.pkr.hcl` | golden AMI |
| `scripts/boot-to-ready.sh` | timing for both paths |
| `../.github/workflows/assignment2-deploy.yml` | pipeline |

State is in the S3 backend (`assignment2/terraform.tfstate`) so my workstation and the pipeline see the same resources.

## 3. Dynamic inventory

The inventory filters on the tags `Assignment=assignment2` and `Role=web` and only running instances. Terraform sets those tags, so they are the link between the two tools. `keyed_groups` makes the group `role_web`. Hosts are shown by their `Name` tag and the SSM connection gets the instance id at run time, so no id or IP address is written in the code. The graph is in `evidence/inventory-graph.txt`.

The golden instance is tagged `Role=golden`, so Ansible never touches it.

## 4. Role

The role has `tasks/`, `defaults/`, `handlers/`, `vars/`, `meta/` and two templates (`evidence/role-tree.txt`). It installs nginx, creates the web root, renders `nginx.conf` and the home page, and enables the service. The port, web root, title, owner, build tag and `server_tokens` come from `defaults/main.yml`. `evidence/template-rendered.txt` is read back from the hosts.

To stay idempotent it only uses modules that check the current state: `dnf` with `state: present` (not `latest`), `file`, `template` and `systemd`. nginx is restarted by a handler only when its config changes. The config template is checked with `nginx -t` before it replaces the real file. I left host names and IPs out of the page, because a baked image would keep the build machine's values.

## 5. Idempotency

I ran `ansible-playbook site.yml` twice on two new hosts without changing anything in between.

| Run | Result per host | Evidence |
|---|---|---|
| 1 | ok=7 changed=6 failed=0 | `evidence/idempotency-run1.txt` |
| 2 | ok=6 changed=0 failed=0 | `evidence/idempotency-run2.txt` |

Run 2 has one less `ok` because the handler does not fire when nothing changed.

## 6. Pipeline and connection method

I chose **Option A, Ansible over SSM** (`community.aws.aws_ssm`). Reasons:

- No inbound SSH. The security group only opens port 80.
- No key pair to create, store or delete.
- The runner uses the same temporary session credentials the Terraform steps already use.
- File transfer uses my existing state bucket, so there is nothing extra to clean up.

Option B would need port 22 reachable from runner addresses that change, plus a cleanup step that must never fail.

The workflow runs a plan on every push to `assignment2/**`. Apply and configure run when it is started with `apply=true`, so a documentation push does not create instances. The Ansible step is directly after `terraform apply` and waits for the SSM agent before it runs the playbook.

I destroyed everything first, then ran the pipeline, so it did the whole job: `Apply complete! Resources: 3 added` followed by `changed=6 failed=0` on both hosts. See `evidence/pipeline-run.png` and the full job log in `evidence/pipeline-log.txt`.

## 7. Golden AMI

Packer 1.11.2 builds from the latest AL2023 image and uses the Ansible provisioner with the same `site.yml`. The only difference is `build_tag=golden-ami`, which shows on the page. The temporary security group only allows my workstation's IP. The build took 3 min 30 s and produced `ami-01b44dc4854a52d79` (`evidence/packer-build.txt`, `evidence/ami-describe.json`, `evidence/golden-ami.png`).

## 8. Boot-to-ready

Both numbers come from the same script and the same two clock positions:

- **Start:** just before the `terraform apply` that launches one t3.micro.
- **Stop:** the first HTTP 200 that returns the site title.

| Path | Time | What happens in that time |
|---|---|---|
| Terraform + Ansible | 76 s | launch, boot, SSM agent registers, nginx install, templates, start |
| Golden AMI | 29 s | launch and boot |

The golden AMI was 47 s faster (about 2.6 times). The Ansible time includes running the playbook from my workstation. Each path was measured once, so small differences should not be read too closely.

## 9. Comparison and recommendation

The golden AMI does not remove work, it moves it. I paid 210 s once to build the image and saved 47 s on every launch, so the build pays for itself in time after about five launches.

**A team that deploys dozens of times a day: golden AMI.** They launch and replace instances all the time, so 47 s per instance adds up quickly, and in an autoscaling group it is the difference in how fast new capacity can take traffic. Every instance from one AMI is the same, and a launch does not depend on package mirrors being up. Rolling back means launching the previous AMI. The cost is that every change, including a security patch, needs a rebuild (about 3.5 minutes here) and then replacing the instances, so this needs to be automated. Old AMIs and snapshots also have to be removed or they keep costing money.

**A team that deploys once a month: Terraform plus Ansible.** For a few long-lived servers, saving 47 s once a month does not matter. There is no image pipeline or snapshots to look after, and a patch or config change is one playbook run on the running servers. Because the role is idempotent it can also be re-run to correct drift. The risk is that a new server built months later may get newer packages than the old ones, because `state: present` installs whatever is current on that day.

For an autoscaling group I would pick the golden AMI. For a handful of long-lived servers I would pick Ansible.

## 10. Problems I hit and changes

- I did not run `install-lab-tools.sh lab6` again. The tools were already on the workstation from Lab 6, with `amazon.aws` pinned to 9.5.0 and `community.aws` 9.3.0.
- The Lab 6 transfer bucket was already deleted, so SSM uses the state bucket.
- Provider and plugin versions are pinned exactly.

## 11. Teardown

All instances and the security group were destroyed, the AMI was deregistered and its snapshot deleted. Output is in `evidence/teardown.txt`.

## 12. Conclusion

Both paths gave the same nginx server from one role. The role changed nothing on a second run, the pipeline built and configured the servers with no manual step and no SSH, and the golden AMI answered in 29 s compared with 76 s.

The approach I would actually adopt is the golden AMI built with the same Ansible role. It gives the faster and more predictable launch, while the role stays the single place where the server is defined and can still be used to configure a live host when debugging. I would only skip the image for a small, rarely changed setup where keeping AMIs up to date costs more effort than it saves.
