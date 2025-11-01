# Email Ghost Protocol

> Turns 'Circling back' into 'seen at 2am and promptly ignored.'

## Overview

Email Ghost Protocol is a smart contract system built on Stacks blockchain that automates email follow-up management with intelligent escalation and prediction capabilities. The system helps users manage email communication by automatically tracking follow-ups and predicting which emails are likely to enter a permanent "maybe" state.

## Features

### 🚀 Auto Follow-up Escalator
The `auto-followup-escalator` contract increases urgency levels every 48 hours until both parties resign from the communication. It tracks:
- Email thread IDs and follow-up states
- Automatic urgency escalation based on time
- Configurable escalation intervals
- Maximum urgency thresholds

### 🕳️ Reply Later Blackhole
The `reply-later-blackhole` contract predicts which emails are likely to enter a permanent "maybe" state. It features:
- Machine learning-inspired prediction scoring
- Behavioral pattern tracking
- Email classification and risk assessment
- Historical data analysis for improved accuracy

## Architecture

The system consists of two independent smart contracts:

1. **auto-followup-escalator.clar** - Manages follow-up scheduling and urgency escalation
2. **reply-later-blackhole.clar** - Predicts and identifies emails at risk of permanent deferral

## Smart Contract Details

### Auto Follow-up Escalator

**Core Functions:**
- `register-email`: Register a new email thread for tracking
- `escalate-urgency`: Automatically increase urgency after time threshold
- `mark-resolved`: Mark an email thread as resolved
- `get-email-status`: Retrieve current status and urgency level

**Data Storage:**
- Email metadata (sender, recipient, subject hash)
- Urgency levels and timestamps
- Resolution status

### Reply Later Blackhole

**Core Functions:**
- `register-email-for-prediction`: Add email to prediction system
- `update-prediction-score`: Adjust likelihood score based on behavior
- `classify-email`: Determine risk category
- `get-blackhole-status`: Check if email is in permanent deferral

**Prediction Factors:**
- Response time patterns
- Number of deferrals
- Subject line characteristics
- Sender history

## Technology Stack

- **Blockchain**: Stacks
- **Language**: Clarity
- **Development Tool**: Clarinet
- **Testing**: Vitest

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Node.js and npm
- Git

### Installation

```bash
# Clone the repository
git clone <repository-url>

# Navigate to project directory
cd Email-Ghost-Protocol

# Check contract syntax
clarinet check

# Run tests
npm test
```

### Development

```bash
# Create a new contract
clarinet contract new <contract-name>

# Check contracts
clarinet check

# Run console
clarinet console
```

## Usage Examples

### Registering an Email for Follow-up

```clarity
(contract-call? .auto-followup-escalator register-email 
  tx-sender 
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7
  0x1234567890abcdef
  u1)
```

### Checking Blackhole Prediction

```clarity
(contract-call? .reply-later-blackhole get-blackhole-status u1)
```

## Testing

Run the test suite:

```bash
npm test
```

Run Clarity checks:

```bash
clarinet check
```

## Configuration

The contracts are configured in `Clarinet.toml`. Each contract has specific settings for:
- Block heights
- Epoch configurations
- Network parameters

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Submit a pull request

## License

MIT License

## Security Considerations

- All email data is hashed before storage
- User authorization required for all state changes
- Immutable audit trail of all escalations
- No personal information stored on-chain

## Roadmap

- [ ] Integration with email clients
- [ ] Advanced ML prediction models
- [ ] Multi-user collaboration features
- [ ] Analytics dashboard
- [ ] Mobile app support

## Support

For issues and questions, please open an issue on GitHub.

---

Built with ❤️ using Clarity and Stacks
