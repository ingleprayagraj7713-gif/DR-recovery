#!/bin/bash

set -e

REGION="us-east-1"

# Blue Cluster
eksctl create cluster \
  --name blue-cluster \
  --region $REGION \
  --version 1.33 \
  --nodegroup-name blue-ng \
  --node-type t3.medium \
  --nodes 2 \
  --managed

# Green Cluster
eksctl create cluster \
  --name green-cluster \
  --region $REGION \
  --version 1.33 \
  --nodegroup-name green-ng \
  --node-type t3.medium \
  --nodes 2 \
  --managed