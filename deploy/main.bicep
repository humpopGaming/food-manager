// Infrastructure for FoodManager.Api on Azure App Service (Linux).
//
// Deliberately reuses the existing Application Insights component
// (appi-foodmanager-prod-uksouth) rather than creating a new one — this
// template only adds the App Service Plan + Web App needed to actually host
// the API, wiring its telemetry into the resource that's already there.
//
// Run via ./deploy-api.ps1, not directly — that script also builds/publishes
// the app and applies secret app settings that deliberately aren't parameters
// here (see the script for why).

targetScope = 'resourceGroup'

@description('Azure region for the new App Service resources. Defaults to West Europe, not the App Insights component\'s own UK South — this subscription currently has no compute quota in UK South (confirmed via deployment validation), only West Europe. Cross-region telemetry wiring to the existing UK South App Insights component works fine regardless.')
param location string = 'westeurope'

@description('Name of the existing Application Insights component to wire this app\'s telemetry into.')
param appInsightsName string = 'appi-foodmanager-prod-uksouth'

@description('App Service Plan SKU. Defaults to B1 (Basic, ~£13/mo) — the live production tier, chosen for Always On (no cold starts). Pass F1 to go back to the free tier and accept its tradeoff (the app idles after ~20 min and cold-starts on the next request) — note that shrinking a live B1 plan to F1 requires first disabling Always On on the site (`az webapp config set --always-on false`); ARM rejects the plan downgrade otherwise.')
param skuName string = 'B1'

@description('Base name used to derive the Plan/Web App names. A short uniqueString suffix is appended to the Web App name since it must be globally unique across all of Azure (it gets a *.azurewebsites.net hostname).')
param baseName string = 'foodmanager'

@description('Environment/deployment slot label, matching this project\'s existing rg-foodmanager-prod-uksouth / appi-foodmanager-prod-uksouth naming convention.')
param envLabel string = 'prod'

@description('OAuth secrets, declared as parameters (not hardcoded) so every redeploy explicitly carries them forward. Nested resource properties like siteConfig.appSettings are replaced wholesale on each deployment, not merged — anything set out-of-band via `az webapp config appsettings set` and left undeclared here gets silently wiped on the next `az deployment group create`. deploy-api.ps1 resolves these from env vars, the already-deployed value, or an interactive prompt before passing them in, so a redeploy without new values just re-applies what was already there.')
@secure()
param googleClientId string = ''

@secure()
param googleClientSecret string = ''

@secure()
param alexaOAuthClientId string = ''

@secure()
param alexaOAuthClientSecret string = ''

@secure()
param alexaSkillId string = ''

var uniqueSuffix = uniqueString(resourceGroup().id)
var regionLabel = replace(toLower(location), ' ', '')
var appServicePlanName = 'asp-${baseName}-${envLabel}-${regionLabel}'
var webAppName = 'app-${baseName}-${envLabel}-${uniqueSuffix}'

resource appInsights 'Microsoft.Insights/components@2020-02-02' existing = {
  name: appInsightsName
}

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  sku: {
    name: skuName
  }
  kind: 'linux'
  properties: {
    reserved: true
  }
}

resource webApp 'Microsoft.Web/sites@2023-12-01' = {
  name: webAppName
  location: location
  kind: 'app,linux'
  identity: {
    // Not consumed yet, but a system-assigned identity costs nothing and is
    // the prerequisite for the natural next hardening step: Key Vault
    // references instead of plain App Settings for the OAuth client secrets
    // (see the deploy script's comments).
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: 'DOTNETCORE|10.0'
      alwaysOn: skuName != 'F1' // Free tier doesn't support Always On — ARM rejects the combination outright
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      http20Enabled: true
      appSettings: [
        {
          // The app wires Application Insights itself via AddApplicationInsightsTelemetry()
          // (Program.cs) using this connection string — deliberately NOT also enabling the
          // platform-level auto-instrumentation extension (ApplicationInsightsAgent_EXTENSION_VERSION),
          // which would double-count telemetry alongside the SDK already baked into the app.
          name: 'ApplicationInsights__ConnectionString'
          value: appInsights.properties.ConnectionString
        }
        {
          name: 'DataStore__BasePath'
          value: '/home/data'
        }
        {
          name: 'Server__BaseUrl'
          value: 'https://${webAppName}.azurewebsites.net'
        }
        {
          name: 'WEBSITE_RUN_FROM_PACKAGE'
          value: '1'
        }
        {
          name: 'GoogleSignIn__ClientId'
          value: googleClientId
        }
        {
          name: 'GoogleSignIn__ClientSecret'
          value: googleClientSecret
        }
        {
          name: 'Alexa__OAuthClientId'
          value: alexaOAuthClientId
        }
        {
          name: 'Alexa__OAuthClientSecret'
          value: alexaOAuthClientSecret
        }
        {
          name: 'Alexa__SkillId'
          value: alexaSkillId
        }
      ]
    }
  }
}

output webAppName string = webApp.name
output defaultHostName string = webApp.properties.defaultHostName
output resourceGroupName string = resourceGroup().name
