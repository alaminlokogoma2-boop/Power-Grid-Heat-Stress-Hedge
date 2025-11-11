# Power Grid Heat Stress Hedge

A parametric blockchain-based hedge system for transmission and distribution (T&D) derating and transformer failures during heatwaves.

## Overview

The Power Grid Heat Stress Hedge provides financial protection against capacity losses in electrical grid infrastructure during extreme heat events. This smart contract system models the relationship between ambient temperature, load conditions, and transformer performance to trigger parametric payouts when grid capacity is compromised.

## Problem Statement

During heatwaves, electrical grid infrastructure faces two critical challenges:

1. **Transformer Derating**: High ambient temperatures combined with increased electrical load cause transformers to operate at elevated temperatures, reducing their safe operating capacity
2. **Equipment Failures**: Prolonged exposure to excessive heat can lead to transformer failures, causing outages and expensive replacements

Traditional insurance products require lengthy claims processes and loss verification. This parametric hedge automates payouts based on modeled conditions, providing immediate liquidity when grid operators need it most.

## System Architecture

The system consists of three interconnected smart contracts:

### 1. Grid Heat Oracle (`grid-heat-oracle.clar`)

Computes ambient temperature plus load-adjusted transformer hotspot temperatures.

**Key Functions:**
- Records ambient temperature data from authorized sources
- Calculates load-based temperature adjustments
- Computes transformer hotspot temperatures using thermal models
- Provides temperature data to downstream contracts

**Data Model:**
- Temperature readings with timestamps
- Transformer load factors
- Hotspot calculation parameters

### 2. Derating Model (`derating-model.clar`)

Estimates capacity loss versus temperature and humidity conditions.

**Key Functions:**
- Models capacity derating curves based on temperature
- Incorporates humidity effects on cooling efficiency
- Calculates percentage of capacity loss
- Maintains derating thresholds and parameters

**Algorithm:**
- Uses industry-standard IEEE/IEC transformer thermal models
- Accounts for ambient conditions and loading patterns
- Provides real-time capacity assessment

### 3. T&D Payouts (`td-payouts.clar`)

Calculates and executes payouts per MW of modeled derating above a specified deductible.

**Key Functions:**
- Monitors derating levels from the derating model
- Applies deductible thresholds
- Calculates payout amounts based on MW capacity loss
- Executes parametric payments to policyholders

**Payout Structure:**
- Deductible: Capacity loss threshold before payouts begin
- Rate: Payment per MW of capacity loss above deductible
- Cap: Maximum payout limit per event

## Use Cases

### Electric Utilities
- Hedge against revenue loss from reduced transmission capacity
- Offset costs of emergency equipment procurement
- Maintain service reliability during peak demand

### Grid Operators
- Financial protection for load-shedding scenarios
- Coverage for forced equipment derating
- Risk management for summer peak periods

### Energy Traders
- Hedge position exposure during heat events
- Protect against congestion pricing impacts
- Manage basis risk in power markets

## Technical Specifications

**Blockchain**: Stacks (Bitcoin Layer 2)  
**Language**: Clarity  
**Contract Standard**: Independent contracts (no cross-contract calls)  
**Data Sources**: Authorized oracle feeds for temperature and load data

## Contract Deployment

Each contract is deployed independently:

```clarity
;; Deploy order:
1. grid-heat-oracle
2. derating-model  
3. td-payouts
```

## Security Features

- **Authorization Controls**: Only approved data providers can update oracle readings
- **Immutable Logic**: Calculation algorithms are fixed at deployment
- **Transparent Execution**: All payout triggers are verifiable on-chain
- **No Counterparty Risk**: Smart contract holds and releases funds automatically

## Data Requirements

### Input Data
- Ambient temperature (°C)
- Relative humidity (%)
- Transformer load (MVA)
- Rated transformer capacity (MVA)

### Output Data
- Hotspot temperature (°C)
- Capacity derating (%)
- Payout amount (currency units per MW)

## Risk Parameters

Parameters can be customized per deployment:

- **Temperature Threshold**: Hotspot temp triggering derating (typically 110-140°C)
- **Deductible**: Capacity loss % before payouts begin (e.g., 5%)
- **Payout Rate**: Currency units per MW of derated capacity
- **Maximum Payout**: Cap on total payout per event
- **Observation Period**: Time window for temperature averaging

## Development

### Prerequisites
- Clarinet CLI
- Stacks wallet
- Node.js (for testing)

### Setup
```bash
clarinet new Power-Grid-Heat-Stress-Hedge
cd Power-Grid-Heat-Stress-Hedge
```

### Testing
```bash
clarinet check
clarinet test
```

### Deployment
```bash
clarinet deploy --testnet
```

## Regulatory Considerations

This parametric hedge product may be subject to:
- Insurance regulations (varies by jurisdiction)
- Derivatives regulations (CFTC in US)
- Energy market regulations (FERC in US)

Consult legal counsel before deployment in production environments.

## Future Enhancements

- Multi-transformer portfolio modeling
- Integration with weather forecast APIs
- Dynamic premium calculation
- Seasonal parameter adjustments
- Cross-chain bridge for settlement in stablecoins

## License

MIT License

## Contact

For questions about implementation or partnership opportunities, please open an issue in this repository.

## Disclaimer

This smart contract system is provided for demonstration and development purposes. Use in production environments requires thorough auditing, legal review, and regulatory compliance verification. The authors assume no liability for financial losses incurred through use of this system.
