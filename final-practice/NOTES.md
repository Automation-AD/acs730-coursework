# Final Practice -- Notes

## Task 5: the monitoring signal

This alarm watches unavailable replicas of acs730-web, so it would have gone off within a few minutes of the broken deployment in Task 2: with the wrong labels no Deployment was created and the missing data counts as breaching, and with containerPort 8080 both Pods stayed unavailable because the probes were refused.

The threshold is more than 0 for three 60 second periods, matching how often the script publishes, so a Pod that stays down is caught while a normal rollout of a few seconds does not raise it.
