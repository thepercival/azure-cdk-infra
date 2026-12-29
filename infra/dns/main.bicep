targetScope = 'resourceGroup'

@description('Complete A record sets for cdkdev.nl.')
param a array
@description('Complete AAAA record sets for cdkdev.nl.')
param aaaa array
@description('Complete CNAME record sets for cdkdev.nl.')
param cname array
@description('Complete MX record sets for cdkdev.nl.')
param mx array
@description('Child-zone NS record sets, including the current HomeLogistics delegation.')
param ns array
@description('Complete SRV record sets for cdkdev.nl.')
param srv array
@description('Complete TXT record sets for cdkdev.nl.')
param txt array
@description('Enable DNSSEC only after the registrar transition has been agreed.')
param enableDnssec bool = false

type delegationSigner = {
  keyTag: int
  algorithm: int
  digest: {
    algorithmType: int
    value: string
  }
}

@description('Child DS record sets. Supply an empty array while the current child remains unsigned.')
param childDelegationSigners {
  name: string
  ttl: int
  records: delegationSigner[]
}[]

module zone 'br/public:avm/res/network/dns-zone:0.6.2' = {
  name: 'cdkdev-public-dns'
  params: {
    name: 'cdkdev.nl'
    enableTelemetry: false
    a: a
    aaaa: aaaa
    cname: cname
    mx: mx
    ns: ns
    srv: srv
    txt: txt
  }
}

resource dnsZone 'Microsoft.Network/dnsZones@2018-05-01' existing = {
  name: 'cdkdev.nl'
}

resource dnssec 'Microsoft.Network/dnsZones/dnssecConfigs@2023-07-01-preview' = if (enableDnssec) {
  parent: dnsZone
  name: 'default'
  dependsOn: [
    zone
  ]
}

resource childDs 'Microsoft.Network/dnsZones/DS@2023-07-01-preview' = [for child in childDelegationSigners: {
  parent: dnsZone
  name: child.name
  properties: {
    TTL: child.ttl
    DSRecords: child.records
  }
  dependsOn: [
    zone
  ]
}]

output nameServers array = zone.outputs.nameServers
