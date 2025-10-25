import time
import json
from dotenv import load_dotenv
from web3 import Web3
import os

load_dotenv()

INFURA = os.getenv("INFURA_KEY")
PRIVATE_KEY = os.getenv("PRIVATE_KEY")
WALLET = os.getenv("WALLET_ADDRESS")
CONTRACT_ADDRESS = os.getenv("CONTRACT_ADDRESS")

web3 = Web3(Web3.HTTPProvider(f"https://mainnet.infura.io/v3/{INFURA}"))
print("Connected:", web3.isConnected())

with open("FlashLoanArbitrageABI.json") as f:
    abi = json.load(f)

contract = web3.eth.contract(address=Web3.toChecksumAddress(CONTRACT_ADDRESS), abi=abi)

def scan_opportunity():
    # Placeholder for real logic
    return True, 10**18  # simulate an opportunity with 1 DAI

while True:
    profitable, amount = scan_opportunity()
    if profitable:
        print("Opportunity found! Executing flash loan...")
        tx = contract.functions.executeArbitrage(
            Web3.toChecksumAddress(os.getenv("DAI")),
            amount,
            0,  # buy from UNISWAP
            1   # sell to SUSHISWAP
        ).build_transaction({
            'from': WALLET,
            'gas': 2000000,
            'nonce': web3.eth.get_transaction_count(WALLET),
        })

        signed = web3.eth.account.sign_transaction(tx, PRIVATE_KEY)
        tx_hash = web3.eth.send_raw_transaction(signed.rawTransaction)
        print("TX sent:", tx_hash.hex())

        with open("log.json", "a") as log:
            json.dump({"tx": tx_hash.hex()}, log)
            log.write("\n")

    time.sleep(10)
