# PredictChain — Full Stack Prediction Market

## Stack
- **Frontend**: React (Create React App)
- **Backend**: Node.js + Express + MongoDB
- **Blockchain**: VeChain (Testnet → Mainnet)
- **Auth**: JWT + VeChain wallet signature
- **Hosting**: Render (backend) + Vercel (frontend)

## Folder Structure
```
predictchain/
├── frontend/       React app
├── backend/        Express API + MongoDB
└── contracts/      Solidity smart contracts (VeChain)
```

## Quick Start

### 1. Backend
```bash
cd backend
npm install
cp .env.example .env   # fill in your values
npm run dev
```

### 2. Frontend
```bash
cd frontend
npm install
cp .env.example .env   # fill in your values
npm start
```

### 3. Contracts
```bash
cd contracts
npm install
npx hardhat compile
npx hardhat run scripts/deploy.js --network vechain_testnet
```

## Environment Variables
See `.env.example` in each folder for required variables.
