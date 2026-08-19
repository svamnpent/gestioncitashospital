targetScope = 'resourceGroup'

@description('Base name used to derive every resource name.')
param appName string = 'hospital-appointments'

@description('Location for all resources.')
param location string = resourceGroup().location

@description('Fully qualified image to run, including registry and tag.')
param containerImage string

@description('JDBC URL of the existing PostgreSQL server.')
param dbUrl string

@description('Database user.')
param dbUsername string

@description('Name of the Key Vault holding the database password.')
param keyVaultName string

var appResourceName = 'ca-${appName}'

resource uami 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' existing = {
  name: 'id-${appName}'
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: replace('acr${appName}', '-', '')
}

resource env 'Microsoft.App/managedEnvironments@2024-03-01' existing = {
  name: 'cae-${appName}'
}

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource containerApp 'Microsoft.App/containerApps@2024-03-01' = {
  name: appResourceName
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uami.id}': {}
    }
  }
  properties: {
    managedEnvironmentId: env.id
    configuration: {
      ingress: {
        external: true
        targetPort: 8080
        transport: 'auto'
      }
      registries: [
        {
          server: acr.properties.loginServer
          identity: uami.id
        }
      ]
      secrets: [
        {
          name: 'db-password'
          keyVaultUrl: '${keyVault.properties.vaultUri}secrets/db-password'
          identity: uami.id
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'api'
          image: containerImage
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: [
            {
              name: 'SPRING_PROFILES_ACTIVE'
              value: 'azure'
            }
            {
              name: 'DB_URL'
              value: dbUrl
            }
            {
              name: 'DB_USERNAME'
              value: dbUsername
            }
            {
              name: 'DB_PASSWORD'
              secretRef: 'db-password'
            }
          ]
          probes: [
            {
              type: 'Readiness'
              httpGet: {
                path: '/actuator/health/readiness'
                port: 8080
              }
              // The JVM plus Hibernate schema validation needs room before the first probe.
              initialDelaySeconds: 45
              periodSeconds: 15
              failureThreshold: 10
            }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
      }
    }
  }
}

output apiUrl string = 'https://${containerApp.properties.configuration.ingress.fqdn}'
output containerAppName string = containerApp.name
