#!/bin/bash

# Ändra detta till de tre första oktetterna i ditt nätverk (t.ex. 192.168.1 eller 10.0.0)
SUBNET="10.10.0"

echo "Skannar nätverket $SUBNET.0/24 efter aktiva IP-adresser..."

# Loopa igenom 1 till 254 och pinga varje adress en gång (-c 1) med 1 sekunds timeout (-W 1)
for ip in {1..254}; do
    ping -c 1 -W 1 "$SUBNET.$ip" > /dev/null 2>&1 && echo "IP-adress $SUBNET.$ip är upptagen (svarar på ping)" &
done

# Vänta på att alla bakgrundsprocesser (&) ska bli klara
wait

echo "Skanningen är slutförd."

# 🄯 (GPLv3)olivesten "niclas.olivesten@gmail.com" https://github.com/olivesten
