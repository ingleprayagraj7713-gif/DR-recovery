pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    parameters {
        choice(
            name: 'RECOVERY_TARGET',
            choices: ['green', 'blue', 'both'],
            description: 'EKS cluster(s) to recover'
        )
    }

    environment {
        AWS_REGION = 'us-east-1'
        AWS_ACCOUNT_ID = '407296935001'
        AWS_CREDENTIALS_ID = 'aws-jenkins'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.IMAGE_TAG = sh(
                        script: 'git rev-parse --short=12 HEAD',
                        returnStdout: true
                    ).trim()
                }
            }
        }

        stage('Validate target') {
            steps {
                script {
                    if (!(params.RECOVERY_TARGET in ['green', 'blue', 'both'])) {
                        error("Unsupported recovery target: ${params.RECOVERY_TARGET}")
                    }
                }
            }
        }

        stage('Build and push images') {
            steps {
                withCredentials([[
                    $class: 'AmazonWebServicesCredentialsBinding',
                    credentialsId: env.AWS_CREDENTIALS_ID
                ]]) {
                    sh '''
                        set -eu
                        aws ecr get-login-password --region "$AWS_REGION" |
                            docker login \
                                --username AWS \
                                --password-stdin \
                                "$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
                    '''
                    script {
                        def targets = params.RECOVERY_TARGET == 'both'
                            ? ['blue', 'green']
                            : [params.RECOVERY_TARGET]

                        for (target in targets) {
                            def context = target == 'blue'
                                ? 'rk relecom app'
                                : 'green'
                            sh """
                                set -eu
                                image="\$AWS_ACCOUNT_ID.dkr.ecr.\$AWS_REGION.amazonaws.com/${target}"
                                docker build --pull \\
                                    --tag "\$image:\$IMAGE_TAG" \\
                                    --tag "\$image:latest" \\
                                    '${context}'
                                docker push "\$image:\$IMAGE_TAG"
                                docker push "\$image:latest"
                            """
                        }
                    }
                }
            }
        }

        stage('Recover EKS deployment') {
            steps {
                withCredentials([[
                    $class: 'AmazonWebServicesCredentialsBinding',
                    credentialsId: env.AWS_CREDENTIALS_ID
                ]]) {
                    script {
                        def targets = params.RECOVERY_TARGET == 'both'
                            ? ['blue', 'green']
                            : [params.RECOVERY_TARGET]

                        for (target in targets) {
                            def cluster = "${target}-cluster"
                            def manifestDir = "cluser${target}-eks"
                            def deployment = "dr-${target}"
                            sh """
                                set -eu
                                aws eks update-kubeconfig \\
                                    --region "\$AWS_REGION" \\
                                    --name '${cluster}' \\
                                    --alias '${cluster}'
                                kubectl --context '${cluster}' \\
                                    --namespace default \\
                                    apply -f '${manifestDir}/'
                                kubectl --context '${cluster}' \\
                                    --namespace default \\
                                    rollout restart deployment/${deployment}
                                kubectl --context '${cluster}' \\
                                    --namespace default \\
                                    rollout status deployment/${deployment} \\
                                    --timeout=5m
                            """
                        }
                    }
                }
            }
        }
    }
}
