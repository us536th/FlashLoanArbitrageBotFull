import time
import json
import os
import requests
from dotenv import load_dotenv
from web3 import Web3
from eth_account import Account
from eth_account.signers.local import LocalAccount
from flashbots import flashbot

load_dotenv()

INFURA = os.getenv("INFURA_KEY")
PRIVATE_KEY = os.getenv("PRIVATE_KEY")
WALLET = os.getenv("WALLET_ADDRESS")
CONTRACT_ADDRESS = os.getenv("CONTRACT_ADDRESS")
DAI = os.getenv("DAI")
USDC = os.getenv("USDC")

web3 = Web3(Web3.HTTPProvider(f"https://mainnet.infura.io/v3/{INFURA}"))
signer: LocalAccount = Account.from_key(PRIVATE_KEY)
flashbot(web3, signer)

print("Connected to Web3:", web3.isConnected())

with open("FlashLoanArbitrageABI.json") as f:
    abi = json.load(f)

contract = web3.eth.contract(address=Web3.toChecksumAddress(CONTRACT_ADDRESS), abi=abi)

def get_token_price(token_address):
    url = f"https://api.coingecko.com/api/v3/simple/token_price/ethereum?contract_addresses={token_address}&vs_currencies=usd"
    try:
        response = requests.get(url)
        data = response.json()
        return float(data[token_address.lower()]["usd"])
    except Exception as e:
        print("Failed to fetch price:", e)
        return None

def scan_opportunity():
    dai_price = get_token_price(DAI)
    usdc_price = get_token_price(USDC)
    if dai_price is None or usdc_price is None:
        return False, 0
    # Arbitrage threshold example: >0.2% price diff
    diff = abs(dai_price - usdc_price) / max(dai_price, usdc_price)
    print(f"DAI: ${dai_price:.6f}, USDC: ${usdc_price:.6f}, Diff: {diff*100:.4f}%")
    if diff > 0.002:
        return True, 10**18  # 1 DAI
    return False, 0

while True:
    profitable, amount = scan_opportunity()
    if profitable:
        print("Profitable DAI/USDC arbitrage found. Sending Flashbots bundle...")

        tx = contract.functions.executeArbitrage(
            Web3.toChecksumAddress(DAI),
            amount,
            0,  # Buy from Uniswap
            1   # Sell to Sushiswap
        ).build_transaction({
            'from': WALLET,
            'gas': 2000000,
            'maxFeePerGas': web3.toWei('50', 'gwei'),
            'maxPriorityFeePerGas': web3.toWei('2', 'gwei'),
            'nonce': web3.eth.get_transaction_count(WALLET),
            'chainId': 1,
        })

        signed_tx = web3.eth.account.sign_transaction(tx, private_key=PRIVATE_KEY)

        bundle = [{
            "signed_transaction": signed_tx.rawTransaction
        }]

        block = web3.eth.block_number + 1
        try:
            result = flashbot.send_bundle(bundle, block)
            print("Flashbots bundle submitted for block", block)
            with open("log.json", "a") as log:
                json.dump({"block": block, "tx": signed_tx.hash.hex()}, log)
                log.write("\n")
        except Exception as e:
            print("Error sending Flashbots bundle:", str(e))

    time.sleep(10)
