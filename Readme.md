\# Digitalni sat na FPGA platformi u VHDL-u



Ovaj repozitorijum sadrži VHDL implementaciju digitalnog sata projektovanog za Spartan FPGA platformu. Sistem obuhvata generisanje vremenskog impulsa, brojanje sati, minuta i sekundi, formatiranje vremena u obliku `HH:MM:SS` i prikaz na HD44780 kompatibilnom LCD displeju u 4-bitnom režimu rada.



\## Funkcionalnosti



\- Generisanje vremenskog impulsa iz ulaznog takta FPGA uređaja

\- Brojanje vremena u formatu `HH:MM:SS`

\- Pretvaranje numeričkih vrednosti u ASCII karaktere

\- Upravljanje HD44780 LCD displejem u 4-bitnom režimu

\- Implementacija konačnih automata za LCD inicijalizaciju i prenos podataka

\- Funkcionalna simulacija pomoću testbench modula



\## Struktura projekta



\- `src/digitalni\_sat\_lcd.vhd` – glavni VHDL modul sistema

\- `sim/tb\_digitalni\_sat\_lcd.vhd` – testbench za funkcionalnu simulaciju

\- `constraints/` – UCF fajl za mapiranje pinova, ukoliko se koristi fizička FPGA ploča



\## Napomena



LCD displej korišćen u projektu posmatra se kao spoljašnji HD44780 kompatibilan LCD modul. Za praktičnu implementaciju na fizičkoj Spartan FPGA ploči potrebno je pravilno povezati LCD modul i definisati odgovarajuću UCF konfiguraciju pinova.



\## Program installation instructions:

YouTube:  https://www.youtube.com/watch?v=qVyKWwKMijI







\## Autor



Aladin Lakota  

Državni univerzitet u Novom Pazaru  

Završni rad, 2026.







