sudo apt update
sudo apt install -y ca-certificates curl docker.io
sudo systemctl start docker
sudo systemctl enable docker
docker --version
sudo docker run hello-world
sudo docker pull nginx
sudo docker images
sudo docker run -d --name mynginx -p 8080:80 nginx
sudo docker ps
sudo docker stop mynginx
sudo docker ps -a
sudo docker start mynginx
sudo docker ps
sudo docker stop mynginx
sudo docker rm mynginx
sudo docker ps -a
