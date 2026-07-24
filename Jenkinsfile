#!/usr/bin/env groovy

/**
 * Enterprise CI/CD Pipeline
 *
 * Stages:
 *   1. Checkout      — pull source from GitHub
 *   2. Build & Test  — compile and run unit tests via Maven
 *   3. Archive       — store JAR as a Jenkins build artifact (fingerprinted)
 *   4. Approval      — manual gate (prod only)
 *   5. Deploy        — Ansible copies JAR, writes systemd unit, starts service
 *   6. Health Check  — embedded in Ansible role; auto-rollback on failure
 *
 * Parameters:
 *   ENVIRONMENT — dev | qa | prod  (default: dev)
 */

pipeline {

    agent any

    parameters {
        choice(
            name: 'ENVIRONMENT',
            choices: ['dev', 'qa', 'prod'],
            description: 'Target deployment environment'
        )
    }

    environment {
        ANSIBLE_HOST_KEY_CHECKING = 'False'
        ANSIBLE_BASE = "${WORKSPACE}/ansible"
        ARTIFACT_NAME = 'demo-app-1.0-SNAPSHOT.jar'
    }

    options {
        buildDiscarder(logRotator(numToKeepStr: '10'))
        timestamps()
        timeout(time: 30, unit: 'MINUTES')
        disableConcurrentBuilds()
    }

    stages {

        // ------------------------------------------------------------------ //
        stage('Checkout') {
            steps {
                echo "Branch: ${env.GIT_BRANCH ?: 'main'}"
                checkout scm
            }
        }

        // ------------------------------------------------------------------ //
        stage('Build & Test') {
            steps {
                sh 'mvn clean package --batch-mode'
            }
            post {
                always {
                    junit testResults: 'target/surefire-reports/*.xml', allowEmptyResults: true
                }
            }
        }

        // ------------------------------------------------------------------ //
        stage('Archive Artifact') {
            steps {
                archiveArtifacts(
                    artifacts: "target/${env.ARTIFACT_NAME}",
                    fingerprint: true,
                    allowEmptyArchive: false
                )
                echo "Archived: target/${env.ARTIFACT_NAME}"
            }
        }

        // ------------------------------------------------------------------ //
        stage('Approval') {
            when {
                expression { params.ENVIRONMENT == 'prod' }
            }
            steps {
                input(
                    message: "Deploy build #${env.BUILD_NUMBER} to PRODUCTION?",
                    ok: 'Deploy to Production',
                    submitterParameter: 'APPROVED_BY'
                )
                echo "Production deploy approved by: ${env.APPROVED_BY ?: 'unknown'}"
            }
        }

        // ------------------------------------------------------------------ //
        stage('Deploy') {
            steps {
                script {
                    def inventoryPath = "${env.ANSIBLE_BASE}/inventories/${params.ENVIRONMENT}/hosts.ini"
                    def playbookPath  = "${env.ANSIBLE_BASE}/deploy.yml"
                    def jarPath       = "${WORKSPACE}/target/${env.ARTIFACT_NAME}"

                    try {
                        sh """
                            ansible-playbook \
                              -i ${inventoryPath} \
                              ${playbookPath} \
                              --extra-vars "jar_source=${jarPath}" \
                              -v
                        """
                    } catch (err) {
                        echo "Deploy failed — initiating automatic rollback to previous version"
                        sh """
                            ansible-playbook \
                              -i ${inventoryPath} \
                              ${env.ANSIBLE_BASE}/rollback.yml \
                              -v
                        """
                        error("Deploy to ${params.ENVIRONMENT} failed and was rolled back. See console above.")
                    }
                }
            }
        }

    }

    // ---------------------------------------------------------------------- //
    post {

        success {
            echo "Pipeline succeeded for environment: ${params.ENVIRONMENT}"
            slackSend(
                channel: '#deployments',
                color: 'good',
                message: """✅ *${env.JOB_NAME}* #${env.BUILD_NUMBER} deployed to *${params.ENVIRONMENT}*
Build URL: ${env.BUILD_URL}"""
            )
        }

        failure {
            echo "Pipeline failed for environment: ${params.ENVIRONMENT}"
            slackSend(
                channel: '#deployments',
                color: 'danger',
                message: """❌ *${env.JOB_NAME}* #${env.BUILD_NUMBER} FAILED for *${params.ENVIRONMENT}*
Console: ${env.BUILD_URL}console"""
            )
        }

        unstable {
            slackSend(
                channel: '#deployments',
                color: 'warning',
                message: "⚠️ *${env.JOB_NAME}* #${env.BUILD_NUMBER} is unstable (test failures?) — ${env.BUILD_URL}"
            )
        }

        always {
            cleanWs(
                cleanWhenNotBuilt: false,
                deleteDirs: true,
                disableDeferredWipeout: true,
                notFailBuild: true,
                patterns: [[pattern: 'target/', type: 'INCLUDE']]
            )
        }

    }

}
