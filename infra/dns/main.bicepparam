using './main.bicep'

param brevoVerificationRecord = az.getSecret(
  readEnvironmentVariable('AZURE_SUBSCRIPTION_ID'),
  'rg-core-dev',
  'kv-cdk-v3-dev',
  'brevo-cdkdev-domain-verification'
)
