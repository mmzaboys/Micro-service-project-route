# Microshop

This Helm chart runs the Microshop gateway and services, along with PostgreSQL,
Redis, an ingress, network policies, and an autoscaler for the order service.

## Run it locally

The chart's default settings use the `gateway.local` hostname and include the
SealedSecret already in this project. That secret was sealed for the `default`
namespace, so install the chart there:

```sh
helm upgrade --install microshop ./helm/microshop \
  --namespace default --create-namespace
```

The cluster needs the Sealed Secrets controller, an NGINX ingress controller,
and a default StorageClass. It also needs a `ghcr-pull-secret` in the
`default` namespace so Kubernetes can pull the service images.

## Dev and prod

The included sealed secret cannot be reused in another namespace. The dev and
prod settings leave it out, so create a `microservices-secrets` secret in the
target namespace before installing. You can use a SealedSecret made for that
namespace or your team's secret manager.

Create `ghcr-pull-secret` in each namespace too, then run:

```sh
helm upgrade --install microshop ./helm/microshop \
  --namespace dev --create-namespace \
  --values ./helm/microshop/values-dev.yaml

helm upgrade --install microshop ./helm/microshop \
  --namespace prod --create-namespace \
  --values ./helm/microshop/values-prod.yaml
```

## Changing settings

Edit `values.yaml` to change service replicas, image tags, ingress settings,
autoscaling limits, or PostgreSQL and Redis storage sizes. The dev and prod
files currently change the gateway replica count and ingress hostname. The
database volumes use the cluster's default StorageClass.
