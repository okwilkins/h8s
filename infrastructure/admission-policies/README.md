# Admission policies

The Kubernetes API server applies these policies before it saves changes to cluster resources.

- [Deployment history](base/deployment-history.yaml) limits each Deployment to two previous revisions for rollback.
