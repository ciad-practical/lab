#!/bin/bash
set -e

W="$HOME/exp8-kubernetes"

if [[ "${1:-}" == "--cleanup" ]]; then
    kubectl delete deploy,svc cloud-app cloud-app-service --ignore-not-found
    exit 0
fi

install_pkg() {
    local p=()
    command -v curl >/dev/null || p+=(curl)
    command -v docker >/dev/null || p+=(docker.io)
    command -v ca-certificates >/dev/null || true
    if ((${#p[@]})); then
        sudo apt-get update -qq
        sudo apt-get install -y -qq "${p[@]}"
    fi
}

install_pkg
sudo systemctl enable --now docker

ARCH=$(uname -m)
[[ "$ARCH" == "x86_64" ]] && ARCH=amd64
[[ "$ARCH" == "aarch64" ]] && ARCH=arm64

if ! command -v kubectl >/dev/null; then
    V=$(curl -fsSL --max-time 10 https://dl.k8s.io/release/stable.txt)
    curl -fsSL --max-time 30 "https://dl.k8s.io/release/$V/bin/linux/$ARCH/kubectl" -o /tmp/kubectl
    sudo install -m 755 /tmp/kubectl /usr/local/bin/kubectl
fi

if ! command -v minikube >/dev/null; then
    curl -fsSL --max-time 30 "https://github.com/kubernetes/minikube/releases/latest/download/minikube-linux-$ARCH" -o /tmp/minikube
    sudo install -m 755 /tmp/minikube /usr/local/bin/minikube
fi

mkdir -p "$W"
sudo chown -R "$USER:$USER" "$W"

docker info >/dev/null

minikube status >/dev/null 2>&1 || minikube start --driver=docker --cpus=2 --memory=2500

if ! kubectl wait --for=condition=Ready nodes --all --timeout=45s; then
    echo "Restarting unhealthy Minikube..."
    minikube delete
    minikube start --driver=docker --cpus=2 --memory=2500
    kubectl wait --for=condition=Ready nodes --all --timeout=90s
fi

cat > "$W/app.yaml" <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cloud-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: cloud-app
  template:
    metadata:
      labels:
        app: cloud-app
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: cloud-app-service
spec:
  selector:
    app: cloud-app
  ports:
  - port: 80
    targetPort: 80
  type: NodePort
EOF

kubectl apply -f "$W/app.yaml"
kubectl rollout status deploy/cloud-app --timeout=60s

kubectl scale deploy/cloud-app --replicas=4
kubectl rollout status deploy/cloud-app --timeout=45s

kubectl scale deploy/cloud-app --replicas=2
kubectl rollout status deploy/cloud-app --timeout=45s

POD=$(kubectl get pods -l app=cloud-app -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod "$POD" --wait=true --timeout=30s
kubectl wait --for=condition=Ready pod -l app=cloud-app --timeout=60s

kubectl get nodes,pods,svc -o wide

echo "Experiment 8 completed successfully!"
echo "Cleanup: bash exp8.sh --cleanup"
