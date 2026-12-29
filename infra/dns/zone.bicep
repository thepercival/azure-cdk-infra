targetScope = 'resourceGroup'

module zone 'br/public:avm/res/network/dns-zone:0.6.2' = {
  name: 'cdkdev-public-dns-zone'
  params: {
    name: 'cdkdev.nl'
    enableTelemetry: false
  }
}

output nameServers array = zone.outputs.nameServers
