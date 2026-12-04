# Helio 2400
### ![For english, click here](README.md)
## Architettura e set di istruzioni

L’Helio 2400 è un processore general purpose a singolo core con un set minimale di istruzioni complesse. Dispone di sedici registri general purpose da 32-bit, un moltiplicatore e un divisore dedicati, un 24-bit bus d'indirizzi e un 16-bit bus di dati. Ogni codice operativo (opcode) occupa un nibble, cioè quattro bit. L’opcode 0 funge da prefisso per sedici sottocodici, portando il totale a 31 istruzioni. La maggior parte delle istruzioni occupa una sola parola da 16 bit. Solo i primi cinque opcode dopo il prefisso richiedono due parole, il che rende la decodifica semplice e veloce. Per semplificarla ulteriormente, la CPU conserva ogni istruzione in un registro da 32 bit dell’unità di controllo (CLU) e la decodifica in quel formato. La selezione della memoria, la memorizzazione dei dati e l’accesso alle periferiche sono affidati a un controller di memoria esterno.

## 1. Panoramica dell’architettura

| Proprietà | Specifica |
|---|---|
| Larghezza interna degli interi | 32 bit, aritmetica nativa senza segno |
| Registri general purpose | 16 × 32 bit (R0–R15), tutti scrivibili |
| Larghezza del bus dati esterno | 16 bit, con segnali di ingresso e di uscita separati |
| Larghezza degli indirizzi esterni | 24 bit, pari a 16.777.216 indirizzi distinti |
| Set di istruzioni | 31 istruzioni, con 15 opcode principali e 16 sottocodici |
| Lunghezza delle istruzioni | 16 o 32 bit |
| Registro istruzione | 32 bit |
| Program counter (PC) | 24 bit |
| Bus dati interni | Tre bus da 32 bit (A, B e C) |
| Esecuzione | Istruzioni eseguite in sequenza, su più cicli di clock |
| Aritmetica | Somma, sottrazione, moltiplicazione, divisione e resto, operazioni logiche bit a bit e scorrimenti logici |
| Salti | Salti assoluti con destinazione immediata, anche condizionati al confronto con zero, e salti per confronto con destinazione in un registro |
| Accesso alla memoria | Trasferimenti da 8 o 16 bit, con coppie di trasferimenti da 16 bit per lo stack |
| Stack | Discendente, gestito in hardware e configurabile da 1 K a 8 K celle, con selezione hardware dell’indirizzamento per parola (×16) o per byte (×8) |
| Interrupt | Un ingresso IRQ mascherabile attivo alto. Quando accetta un interrupt, la CPU salva il PC e salta all’indirizzo configurato in un registro modificabile dal programma. |
| Numeri casuali | Generatore pseudocasuale xorshift da 32 bit che avanza a ogni ciclo di clock |
| Indirizzo di avvio | `0x000000` |

Se il controller esterno assegna un byte a ogni indirizzo, l’interfaccia può indirizzare 16 MiB. La CPU non implementa direttamente una mappa di memoria, RAM, ROM, cache, MMU, GPU, controller per periferiche o temporizzazioni specifiche per una tecnologia di memoria. I quattro file RTL non stabiliscono la frequenza di clock nominale di progetto, i limiti temporali dell’implementazione fisica o le risorse hardware necessarie.

## 2. Stato del processore dal punto di vista del programmatore

| Elemento | Larghezza in bit | Funzione |
|---|---:|---|
| R0–R15 | 32 | Registri general purpose |
| PC | 24 | Indirizzo del prossimo prelievo di istruzione. Avanza di due per ogni parola prelevata. |
| IT | 25 | I bit 23:0 contengono l’indirizzo della routine di interrupt. Il bit 24 a 1 disabilita gli interrupt, a 0 li abilita. |
| Registro istruzione | 32 | Conserva le parole prelevate per la decodifica. Il software non può accedervi direttamente. |
| Stato del PRNG | 32 | Stato interno del generatore xorshift, campionato con RND. |

Il software può leggere il PC con `MOVPC`. Il valore restituito è il PC sequenziale, già avanzato e portato a 32 bit aggiungendo zeri a sinistra. Quando un indirizzo proviene da un registro, si usano solo i 24 bit meno significativi. I calcoli sul PC e sugli indirizzi avvengono modulo 2²⁴. La CPU non conserva flag di riporto, overflow, segno o zero per le istruzioni successive.

## 3. Formato delle istruzioni

La prima parola prelevata occupa i bit 31:16 del registro istruzione. Solo gli opcode principali da `1` a `5` richiedono una seconda parola, che viene caricata nei bit 15:0. Con tutti gli altri opcode la metà bassa conserva il valore precedente e l’istruzione lo ignora.

```text
Prima parola                       Seconda parola (se richiesta)
 15   12 11    8 7     4 3     0    15                        0
+-------+-------+-------+-------+  +---------------------------+
|   O   |   A   |   B   |   C   |  |             L             |
+-------+-------+-------+-------+  +---------------------------+
 IR31:28 IR27:24 IR23:20 IR19:16     IR15:0
```

- `O` è l’opcode principale. Se vale zero, `A` contiene il sottocodice.
- `A`, `B` e `C` sono campi da quattro bit. Di solito identificano registri, ma il loro significato dipende dall’istruzione.
- `I24 = {B,C,L}` è un valore immediato o un indirizzo assoluto di destinazione da 24 bit. B è il nibble più significativo.
- `F = IR[16]` è il bit meno significativo di C. LOAD e STORE lo usano per selezionare la larghezza del trasferimento.
- `N = IR[23:16]` è il campo da otto bit che specifica la larghezza del risultato di RND.

Un registro è codificato direttamente con il suo numero, da 0 per R0 a F per R15. Nelle tabelle che seguono, le cifre esadecimali indicano nibble letterali e le lettere minuscole indicano campi. Una `x` identifica un campo ignorato, da porre a zero per ottenere la codifica canonica. Le sei cifre esadecimali `iiiiii` rappresentano I24. Uno spazio tra due gruppi indica l’inizio della seconda parola. Questa notazione descrive la codifica logica per parole. Il controller esterno deve fornire la prima parola prima della seconda.

## 4. Set di istruzioni completo

Nelle tabelle, `r[a]` indica il contenuto del registro A e `u24(v)` indica il valore di v troncato a 24 bit. `M8` e `M16` rappresentano rispettivamente un trasferimento di un byte e di una parola tramite il controller. `PCseq` è il valore del PC dopo il prelievo dell’intera istruzione. I risultati aritmetici sono troncati a 32 bit. I registri mostrati nella sintassi sono esemplificativi e rispettano l’ordine effettivo degli operandi nella codifica.

### 4.1 Opcode principali (O = 1–F)

| Codifica | Parole | Istruzione | Operazione |
|---|---:|---|---|
| `1aii iiii` | 2 | LOADI Ra, I24 | Copia I24 in r[a], estendendolo con zeri. |
| `2xii iiii` | 2 | JMP I24 | PC = I24. |
| `3aii iiii` | 2 | JZ Ra, I24 | Se r[a] == 0, PC = I24. |
| `4aii iiii` | 2 | JNZ Ra, I24 | Se r[a] != 0, PC = I24. |
| `5xii iiii` | 2 | CALL I24 | Inserisce il PC nello stack come valore da 32 bit. Se l’operazione è accettata, PC = I24. |
| `6xxx` | 1 | RET | Estrae dallo stack l’indirizzo di ritorno. Se l’operazione è accettata, ne copia i 24 bit meno significativi nel PC. |
| `7abx` | 1 | SHL Ra, Rb | Scorre logicamente r[a] verso sinistra di r[b][5:0] posizioni e scrive il risultato in r[a]. |
| `8abx` | 1 | SHR Ra, Rb | Scorre logicamente r[a] verso destra di r[b][5:0] posizioni e scrive il risultato in r[a]. |
| `9abc` | 1 | JLT Ra, Rb, Rc | Se r[a] < r[b] nel confronto senza segno, PC = u24(r[c]). |
| `Aabc` | 1 | JGT Ra, Rb, Rc | Se r[a] > r[b] nel confronto senza segno, PC = u24(r[c]). |
| `Bann` | 1 | RND Ra, N | Scrive in r[a] il valore pseudocasuale campionato, mascherato alla larghezza richiesta. |
| `Cabc` | 1 | LOAD Ra, Rb [, F] | Legge M8 o M16 all’indirizzo u24(r[b]) e scrive il valore in r[a], estendendolo con zeri. |
| `Dabc` | 1 | STORE Ra, Rb [, F] | Scrive gli 8 o 16 bit meno significativi di r[b] in M8 o M16 all’indirizzo u24(r[a]). |
| `Eabc` | 1 | WCHR Ra, Rb, Rc | Scrive {r[b][7:0], r[c][7:0]} in M16 all’indirizzo u24(r[a]). |
| `Fabc` | 1 | RCHR Ra, Rb, Rc | Legge M16 all’indirizzo u24(r[a]). Copia il byte alto in r[b] e quello basso in r[c], estendendo entrambi con zeri. |

Per LOAD e STORE, porre C a `0` per un trasferimento da 8 bit o a `1` per un trasferimento da 16 bit. I tre bit superiori di C sono ignorati. Ogni opcode offre quindi due modalità, entrambe comprese nella stessa istruzione principale. All’interno dell’unità di accesso alla memoria (LSU), le modalità a parola intera si chiamano `LSU_LOAD2` e `LSU_STOR2`.

Personalmente, in assembly troverei sensato sia chiamarle LOAD2 e STORE2, sia dare al programmatore la possibilità di specificare un terzo operando facoltativo. Lascio la scelta a chi scrive l’assemblatore.

Per WCHR e RCHR, il codice sorgente identifica il byte alto come dato di palette o attributo e quello basso come codice del carattere. A livello elettrico si tratta di un trasferimento generico di due byte raggruppati in una parola. RCHR scrive prima il registro destinato al byte alto e, al ciclo successivo, quello destinato al byte basso. Se i due campi indicano lo stesso registro, il suo valore finale è il byte basso. La LSU acquisisce tutti gli ingressi della richiesta prima di scrivere nei registri. Anche il registro che contiene l’indirizzo può quindi fungere da destinazione.

### 4.2 Gruppo degli opcode estesi (O = 0)

Tutte e sedici le istruzioni del gruppo occupano una parola. In genere B indica il registro di destinazione o il primo operando e C il secondo operando.

| Codifica | Istruzione | Operazione |
|---|---|---|
| `00xx` | NOP | Nessuna operazione a livello architetturale. |
| `01xx` | HALT | Sospende il prelievo delle istruzioni fino al reset. |
| `02bx` | PUSH Rb | Inserisce nello stack tutti i 32 bit di r[b]. |
| `03bx` | POP Rb | Estrae 32 bit dallo stack e li scrive in r[b]. |
| `04bc` | ADD Rb, Rc | r[b] = r[b] + r[c]. |
| `05bc` | MUL Rb, Rc | r[b] riceve i 32 bit meno significativi di r[b] × r[c]. |
| `06bc` | SUB Rb, Rc | r[b] = r[b] − r[c]. |
| `07bc` | DIV Rb, Rc | r[b] riceve il quoziente della divisione senza segno r[b] / r[c]. |
| `08bc` | MOD Rb, Rc | r[b] riceve il resto della divisione senza segno r[b] / r[c]. |
| `09bc` | AND Rb, Rc | r[b] = r[b] AND r[c]. |
| `0Abc` | OR Rb, Rc | r[b] = r[b] OR r[c]. |
| `0Bbc` | XOR Rb, Rc | r[b] = r[b] XOR r[c]. |
| `0Cbx` | NOT Rb | Inverte tutti i bit di r[b]. |
| `0Dbc` | MOV Rb, Rc | r[b] = r[c]. |
| `0Ebx` | MOVPC Rb | Copia PCseq in r[b], estendendolo con zeri. |
| `0Fbx` | IRET modalità | Copia RPC nel PC, azzera RPC e aggiorna IT in base a B (sezione 8). |

### 4.3 Esempi di codifica

| Operazione | Parole da 16 bit prelevate |
|---|---|
| NOP | `0000` |
| HALT | `0100` |
| LOADI R2, 0x123456 | `1212 3456` |
| ADD R2, R3 | `0423` |
| MOV R4, R2 | `0D42` |
| LOAD R2, R3 (byte) | `C230` |
| LOAD R2, R3 (parola) | `C231` |
| STORE R3, R2 (parola) | `D321` |
| JLT R2, R3, R4 | `9234` |
| CALL 0x001234 | `5000 1234` |
| RET | `6000` |
| WCHR R3, R2, R4 | `E324` |
| RCHR R3, R2, R4 | `F324` |
| RND R5, 8 | `B508` |
| IRET modalità 0 | `0F00` |

## 5. Aritmetica intera e generazione di numeri pseudocasuali

Tutte le operazioni aritmetiche native sugli interi e tutti i confronti d’ordine operano su valori senza segno. ADD e SUB lavorano modulo 2³². MUL restituisce solo i 32 bit meno significativi del prodotto. Il software può rappresentare e manipolare anche valori con segno. A dire il vero, però, non sapevo come implementare l’aritmetica con segno, quindi non ho previsto istruzioni native per gestirla. Va dunque emulata via software.

I sei bit meno significativi del secondo operando specificano di quante posizioni effettuare lo scorrimento (da 0 a 63). Per valori da 32 a 63 il risultato è zero. I bit superiori del registro sono ignorati, quindi, per esempio, 64 equivale a uno scorrimento di zero posizioni. SHR inserisce sempre zeri a sinistra. In caso di divisione per zero, il valore sentinella dipende dall’istruzione. DIV restituisce `0xFFFFFFFF` e MOD restituisce `0x00000000`. Ho pensato che, conoscendo questo comportamento, un programmatore potesse sfruttarlo per porre a uno o azzerare tutti i bit di un registro con una sola istruzione, senza appesantire l’ISA.

### Unità aritmetiche

| Unità | Implementazione | Completamento |
|---|---|---|
| ALU | Operazioni combinatorie da 32 bit | Scrittura nel registro sul fronte di clock dello stato di esecuzione |
| Comparatore | A == 0, A < B e A > B senza segno | Decisione di salto combinatoria |
| Moltiplicatore | Scorrimenti e somme in base 4, due bit per volta, accumulatore da 32 bit | 16 cicli di iterazione dopo l’avvio. Il segnale di fine operazione attiva la scrittura del risultato. |
| Divisore | Scorrimenti, confronti e sottrazioni senza segno, registro di lavoro da 65 bit | 32 cicli di iterazione dopo l’avvio. Il segnale di fine operazione attiva la scrittura del risultato. |
| Divisore con divisore nullo | Valori sentinella fissi in uscita | Segnale di fine operazione attivo all’accettazione del comando di avvio |
| RNG | Xorshift32 con maschera in uscita | Campionamento sul fronte di clock di esecuzione, scrittura del risultato in WAIT |

Il conteggio delle iterazioni esclude il prelievo dell’istruzione, l’invio del comando da parte della CLU e il fronte di clock su cui viene scritto il risultato finale.

Al reset, il generatore di numeri pseudocasuali viene inizializzato con il seme `0xDEADBEEF`. A ogni ciclo di clock in cui il reset è inattivo, lo stato interno avanza anche se la CPU sta eseguendo un’istruzione diversa da RND.

```text
x = state
x = x XOR (x << 13)
x = x XOR (x >> 17)
x = x XOR (x << 5)
state = x                       # se lo stato precedente era zero, riparti dal seme
```

RND campiona lo stato precedente all’aggiornamento. Quando il bit più significativo di N vale 1, la larghezza richiesta è di 32 bit. Altrimenti la indicano i sette bit inferiori. Una larghezza di almeno 32 restituisce tutti i bit, una larghezza pari a zero restituisce zero e una larghezza da 1 a 31 restituisce il numero corrispondente di bit meno significativi. Con questa implementazione, a voler essere precisi, si può parlare solo di un generatore di numeri «pseudocasuali». Se si sa da quanto tempo il processore è in funzione e in quale ciclo viene eseguita RND, il risultato è deterministico.

## 6. Interfaccia di memoria e trasferimenti

La CPU corrisponde al modulo `helio2400` nel file `cpu.v`. La tabella descrive le porte logiche esterne del modulo. La piedinatura fisica dipende dall’implementazione.

| Segnale | Direzione | Bit | Funzione |
|---|---|---:|---|
| clock | Ingresso | 1 | Clock della CPU, attivo sul fronte di salita |
| reset | Ingresso | 1 | Reset attivo alto |
| interrupt | Ingresso | 1 | IRQ mascherabile attiva alta |
| memready | Ingresso | 1 | Segnala la disponibilità del controller e il completamento del trasferimento |
| data_in | Ingresso | 16 | Dati restituiti dal controller di memoria |
| stackconfig | Ingresso | 3 | Configura la dimensione dello stack e il passo tra gli indirizzi delle celle |
| stackoffset | Ingresso | 24 | Indirizzo di base delle celle dello stack |
| addr_out | Uscita | 24 | Indirizzo richiesto |
| data_out | Uscita | 16 | Dati da scrivere |
| mem_req | Uscita | 1 | Richiesta di una transazione di memoria |
| mem_write | Uscita | 1 | Indica una scrittura durante la fase di richiesta |
| writeword | Uscita | 1 | Seleziona la larghezza del trasferimento (0 per un byte, 1 per una parola) |

In totale sono 90 bit di segnale logici, esclusi alimentazione, massa e dettagli dell’implementazione fisica degli ingressi e delle uscite. Il controller esterno arbitra le richieste e le traduce in accessi alla memoria o alle periferiche. All’interfaccia della CPU, istruzioni e dati condividono lo stesso bus indirizzi.

### 6.1 Protocollo di richiesta e conferma

1. La LSU accetta un’operazione dalla CLU e memorizza l’indirizzo, i dati e i campi di destinazione pertinenti.
2. La LSU porta `mem_req` a 1. I segnali `mem_write`, `writeword`, `addr_out` e `data_out` descrivono la transazione. Il controller deve acquisire la richiesta insieme ai segnali che la caratterizzano.
3. Il controller porta `memready` a 0 per confermare di aver preso in carico la richiesta e segnalare che è occupato. La LSU deve rilevare lo zero su un fronte di salita del clock. A quel punto disattiva `mem_req` e `mem_write`. Il controller deve quindi ricordare se si tratta di una scrittura anche dopo che `mem_write` è tornato a zero.
4. Il controller completa il trasferimento, presenta dati validi su `data_in` se si tratta di una lettura e riporta `memready` a 1. La LSU rileva il completamento su un fronte di salita successivo, solo dopo aver osservato la fase a livello basso.
5. La LSU scrive il risultato nei registri, se necessario, o avvia il secondo trasferimento dello stack. Al termine segnala il completamento alla CLU.

A riposo, il livello previsto di `memready` è alto. Se il controller mantiene sempre alto il segnale, la CPU resta in attesa, perché la LSU deve osservare prima il livello basso e poi quello alto. Il codice RTL non prevede timeout, segnali di errore del bus o meccanismi per ritentare una transazione. Gli ingressi devono rispettare i vincoli temporali del dominio di clock. La CPU non contiene sincronizzatori espliciti per `memready` o `interrupt`.

### 6.2 Rappresentazione dei dati all’interfaccia

| Trasferimento | writeword | Dati letti o scritti |
|---|---:|---|
| LOAD di un byte | 0 | Legge `data_in[15:8]` ed estende il valore con zeri |
| STORE di un byte | 0 | Presenta in uscita `{register[7:0], 8'h00}` |
| LOAD di una parola | 1 | Legge tutti i 16 bit ed estende il valore con zeri |
| STORE di una parola | 1 | Presenta in uscita i bit 15:0 del registro |
| Prelievo di un’istruzione | 1 | Legge tutti i 16 bit |
| WCHR/RCHR | 1 | Attributo nel byte alto, carattere nel byte basso |
| Trasferimento dello stack | 1 | Una metà da 16 bit per transazione |

Un singolo byte viaggia sempre sulle otto linee più significative del bus dati, anche quando l’indirizzo è dispari. Spetta al controller esterno selezionare le linee appropriate sul lato memoria o tradurre l’indirizzo del byte. Le convenzioni delle porte e l’ordine di prelievo delle parole di istruzione sono definiti esplicitamente. Il solo codice RTL della CPU non determina l’ordine fisico dei byte all’interno di una parola da 16 bit sul lato del controller esterno, i requisiti di allineamento o la mappa di memoria. Le normali operazioni di lettura e scrittura non verificano l’allineamento e non incrementano automaticamente l’indirizzo. Per trasferire un valore da 32 bit nella memoria ordinaria, il software deve gestire più trasferimenti. Per lo stack, PUSH e POP eseguono direttamente la coppia di trasferimenti.

## 7. Stack hardware e sottoprogrammi

Dal punto di vista della CPU, lo stack risiede in una memoria esterna accessibile tramite la LSU, anche se una particolare implementazione può collocarlo sullo stesso chip della CPU. Il puntatore allo stack (SP) contiene un indice di cella da 13 bit. Lo stack cresce verso gli indici inferiori e SP indica la prossima cella libera. La cella zero è inutilizzabile. Dato che SP parte da un valore dispari e ogni elemento occupa due celle, è possibile che, alla massima profondità, anche la cella uno sia inutilizzabile. A dire il vero, su questo ho ancora un dubbio. Ogni PUSH, POP, CALL o RET trasferisce due parole da 16 bit.

### 7.1 Configurazione

| stackconfig[1:0] | SP iniziale / topstack | Celle nominali | Byte nominali | Numero massimo di elementi da 32 bit |
|---|---:|---:|---:|---:|
| 00 | 1023 | 1024 | 2048 | 511 |
| 01 | 2047 | 2048 | 4096 | 1023 |
| 10 | 4095 | 4096 | 8192 | 2047 |
| 11 | 8191 | 8192 | 16384 | 4095 |

`stackconfig[2]` seleziona il passo tra due celle consecutive. Con il bit a zero, a ogni cella da 16 bit corrisponde un’unità di indirizzo (regione dello stack indirizzata per parola). Con il bit a uno, a ogni cella corrispondono due unità di indirizzo (regione indirizzata per byte).

```text
indirizzo(cella) = (stackoffset + cella × passo) mod 2^24
```

Il limite superiore dello stack e il valore iniziale di SP vengono impostati al primo fronte di salita del clock grazie all’inizializzazione all’accensione `first_boot = 0`. I reset successivi conservano entrambi i valori. Al primo fronte di clock, mantenere attivo il reset e stabile la configurazione. L’implementazione fisica deve garantire il valore iniziale previsto all’accensione. Tenere stabili tutti gli ingressi di configurazione durante l’uso dello stack. Una modifica della dimensione dopo la prima inizializzazione non aggiorna il limite superiore memorizzato. Inoltre, gli ingressi che definiscono passo e base non vengono acquisiti insieme come un’unica configurazione.

### 7.2 Ordine delle operazioni di PUSH e POP

Esempio con valore `0x12345678` e SP iniziale uguale a S.

```text
Indice di cella più alto
  S      0x1234     prima scrittura (metà alta)
  S-1    0x5678     seconda scrittura (metà bassa)
  S-2    libera     posizione di SP dopo una PUSH riuscita
Indice di cella più basso
```

PUSH scrive la metà alta nella cella SP e la metà bassa nella cella SP−1. Al completamento del secondo trasferimento, SP diminuisce di due. POP legge la metà bassa da SP+1 e la metà alta da SP+2, quindi ricostruisce il valore da 32 bit. Al completamento del secondo trasferimento incrementa SP di due, poi scrive il registro di destinazione.

CALL usa lo stesso meccanismo di PUSH e salva `{8'h00, PCseq}`. Il PC assume l’indirizzo di destinazione immediato solo dopo che entrambi i trasferimenti sono riusciti. RET usa lo stesso meccanismo di POP e copia nel PC i 24 bit meno significativi del valore recuperato. È possibile annidare chiamate a sottoprogrammi fino a esaurire la capacità dello stack. Questi file non prevedono il salvataggio automatico dei registri general purpose né definiscono una convenzione di chiamata.

### 7.3 Controllo dei limiti e comportamento al reset

- PUSH e CALL sono accettate solo se `SP >= 2`. POP e RET sono accettate solo se `SP + 2 <= topstack`. Il controllo comprende entrambe le metà e precede qualsiasi richiesta di memoria.
- Un’operazione rifiutata termina senza trasferire dati, modificare SP o scrivere nel registro di destinazione. Se CALL o RET vengono rifiutate, il PC continua a indicare l’istruzione sequenziale successiva. La CPU non imposta flag di errore e non genera eccezioni.
- SP cambia solo al completamento della seconda transazione. Un reset prima di quel momento lo lascia all’ultimo valore confermato. Le scritture nella memoria esterna, però, non sono atomiche. Se la prima metà è già stata scritta, può restare in memoria. Se il reset avviene dopo l’aggiornamento di SP ma prima che POP scriva il registro, il valore estratto può andare perso.
- Il controllo dei limiti usa gli indici delle celle. Spetta alla scheda fornire spazio sufficiente nella regione di memoria effettivamente mappata ed evitare che il calcolo degli indirizzi riparta da zero per traboccamento o invada altre regioni.

## 8. Interrupt, avvio e arresto

Il processore dispone di un vettore di interrupt e di un unico registro dedicato all’indirizzo di ritorno (RPC). `IT[24]` è il bit di maschera attivo alto (1 = interrupt disabilitati, 0 = abilitati). `IT[23:0]` contiene l’indirizzo assoluto della routine di servizio. Il reset maschera gli interrupt e azzera il vettore, RPC e il PC.

La CPU verifica se IRQ è attiva al termine del prelievo della prima parola di una nuova istruzione, prima della decodifica. Se gli interrupt sono abilitati e la CPU non è in HALT, la CLU scarta la parola appena prelevata, ne salva l’indirizzo in RPC, maschera IRQ, carica nel PC l’indirizzo del vettore e comincia a prelevare le istruzioni della routine di servizio. Un’istruzione non viene mai interrotta a metà dell’esecuzione o durante il prelievo della seconda parola. Il prelievo esterno della prima parola è però già avvenuto e può ripetersi al ritorno.

IRQ è sensibile al livello. La CPU non accoda le richieste e non memorizza i fronti del segnale. Un impulso breve può quindi sfuggire se è già terminato quando la CPU verifica IRQ. Se invece IRQ è ancora attiva quando gli interrupt vengono riabilitati, può provocare un nuovo interrupt. RPC contiene un solo indirizzo di ritorno. Per evitare sovrapposizioni, quando la CPU accetta un interrupt pone `IT[24]` a 1, disabilitando ulteriori interrupt fino all’esecuzione di IRET o all’azzeramento manuale del bit 24. Questa maschera è l’unica protezione contro la sovrascrittura di RPC.

### 8.1 Modalità di IRET

| B | Parola canonica | Effetto su IT |
|---|---|---|
| 0 | `0F00` | Ritorna dalla routine e abilita gli interrupt |
| 1 | `0F10` | Disabilita gli interrupt |
| 2 | `0F20` | Abilita gli interrupt |
| 3 | `0F30` | Imposta l’indirizzo della routine di interrupt a PC + 2 |
| 4 | `0F40` | Imposta l’indirizzo come nella modalità precedente e abilita gli interrupt |
| 5–F | `0F50`–`0FF0` | Abilita gli interrupt (comportamento predefinito) |

All’ingresso in una routine di interrupt, la CPU salva automaticamente solo il PC e maschera IRQ. Il software deve preservare i registri che la routine modifica. Un’IRQ non fa uscire la CPU da HALT. Il reset fa uscire la CPU da HALT, azzera PC, RPC, IT, il registro istruzione e i registri general purpose, e reinizializza il generatore pseudocasuale e lo stato transitorio delle unità aritmetiche e della LSU. Dopo la prima inizializzazione, SP e il limite superiore configurato dello stack vengono conservati. Il reset della CPU non cancella la memoria esterna.

## 9. Organizzazione interna

La CLU governa la sequenza di esecuzione delle istruzioni. Seleziona i registri operando, instrada il risultato sul bus C e ne controlla la scrittura nel registro di destinazione. Per avviare un calcolo o un accesso alla memoria invia un breve codice operativo o un segnale di avvio all’unità funzionale dedicata.

![Diagramma del flusso dei dati](docs/Dataflow-diagram.png)

Il disegno mostra i collegamenti funzionali. All’uscita del multiplexer compare solo il valore della sorgente selezionata. Le sorgenti non sono collegate elettricamente in parallelo. A e B sono uscite del banco registri. La terza porta di lettura entra nel multiplexer, senza costituire un quarto bus dati interno indipendente. Il bus C trasporta sia il terzo operando sia i dati da riscrivere nei registri, per i quali è l’unico percorso disponibile. Durante una scrittura, quindi, C non può trasportare contemporaneamente un terzo operando di valore diverso. La CLU evita il conflitto distribuendo le operazioni su cicli distinti. Per le operazioni di memoria, la LSU acquisisce gli operandi prima delle successive scritture nei registri.

### 9.1 Multiplexer del bus C

| Selettore | Sorgente |
|---:|---|
| 0 | Porta di lettura C del banco registri |
| 1 | Bus dati interno A |
| 2 | Risultato dell’ALU |
| 3 | Uscita dati interna della LSU |
| 4 | Risultato del moltiplicatore |
| 5 | Quoziente del divisore |
| 6 | Resto del divisore |
| 7 | Risultato del generatore pseudocasuale |
| 8 | Immediato da 24 bit esteso con zeri |
| 9 | PC da 24 bit esteso con zeri |

Il banco registri offre tre porte di lettura asincrone e una porta di scrittura attiva sul fronte di salita del clock. Un segnale di controllo separato indica l’indice del registro di destinazione. Il bus C trasporta i **dati** da scrivere. Il reset azzera in modo asincrono tutti i registri general purpose.

### 9.2 Ciclo di istruzione della CLU

| Stato | Funzione | Transizione |
|---|---|---|
| FETCH1 | Richiede alla LSU la prima parola da 16 bit. Al completamento accetta un’eventuale IRQ oppure carica la metà alta del registro istruzione (IR) e avanza il PC. | Passa a DECODE. Resta in FETCH1 in caso di salto al vettore IRQ o di HALT. |
| DECODE | Esamina l’opcode principale per determinare la lunghezza dell’istruzione. | FETCH2 per gli opcode da 1 a 5, altrimenti EXECUTE |
| FETCH2 | Richiede la seconda parola, la carica nella metà bassa di IR e avanza il PC. | EXECUTE quando la LSU segnala il completamento |
| EXECUTE | Instrada gli operandi letti dai registri e completa le operazioni semplici oppure avvia un’unità funzionale. | FETCH1 per le istruzioni semplici. WAIT per LSU, moltiplicatore, divisore o RNG. |
| WAIT | Conserva il contesto dell’istruzione, scrive i risultati quando sono pronti e aggiorna il PC per CALL e RET andate a buon fine. | FETCH1 quando termina l’unità interessata. RND termina dopo un ciclo in WAIT. |

La CPU esegue una sola istruzione alla volta. La latenza della memoria incide direttamente sia sul prelievo delle istruzioni sia sugli accessi ai dati. Per MUL e DIV, la CLU invia un solo comando di avvio in EXECUTE e attende il segnale di completamento dell’unità corrispondente. La LSU può richiedere cicli distinti di scrittura nei registri prima di segnalare il completamento, come avviene con RCHR. Il tempo di esecuzione delle istruzioni dipende quindi dal controller di memoria.

### 9.3 Operazioni e stati della LSU

| Codice interno della LSU | Operazione |
|---:|---|
| 0 | NOP |
| 1 | LOAD (byte) |
| 2 | STORE (byte) |
| 3 | LOAD2 (parola) |
| 4 | STOR2 (parola) |
| 5 | PUSH |
| 6 | POP |
| 7 | CALL |
| 8 | RET |
| 9 | WCHR |
| 10 | RCHR |
| 11 | FETCH |

La LSU segue la sequenza IDLE → MEMWAIT → NEXT (facoltativo, per il secondo trasferimento) → WB1/WB2 (se necessari) → DONE → IDLE. Le operazioni sullo stack che vengono rifiutate passano direttamente a DONE. In IDLE la LSU acquisisce gli operandi della richiesta e verifica la capacità dello stack. In MEMWAIT gestisce il protocollo di richiesta e conferma con il controller esterno. In NEXT modifica l’indirizzo memorizzato in base al passo dello stack. In WB1 e WB2 presenta alla CLU i dati validi insieme ai rispettivi registri di destinazione. In DONE restituisce, a seconda dell’operazione, la parola di istruzione prelevata o l’indirizzo di ritorno ricostruito per RET, e attiva `lsu_done`.

### 9.4 Codici operativi interni dell’ALU

| Codice | Operazione |
|---:|---|
| 0 | ADD |
| 1 | SUB |
| 2 | AND |
| 3 | OR |
| 4 | XOR |
| 5 | NOT |
| 6 | SHL |
| 7 | SHR |

Il moltiplicatore e il divisore dispongono di segnali dedicati di avvio e completamento e non richiedono ulteriori codici operativi dell’ALU. Entrambi ricevono direttamente A e B. Il divisore produce insieme quoziente e resto. La CLU seleziona quale delle due uscite instradare sul bus C.

## 10. Organizzazione dei sorgenti e ambito dell’implementazione

| File fornito | Moduli e funzioni |
|---|---|
| `cpu.v` | `helio2400` integra i moduli al livello superiore ed espone le porte esterne. |
| `clu.v` | `mux`, `comparator`, `register_file`, `rngen` e `clu` gestiscono la selezione dei percorsi dati, i registri, il generatore pseudocasuale, la decodifica e il controllo delle istruzioni. |
| `lsu.v` | `lsu` gestisce il protocollo di memoria esterno, lo stack, il trasferimento di caratteri e attributi raggruppati in una parola e la scrittura dei risultati nei registri. |
| `alu.v` | `helio_alu`, `multiplier` e `divider` eseguono le operazioni sugli interi. |

---

In fin dei conti, l’Helio 2400 è stato un progetto per imparare. Ho fatto le cose a modo mio. Mica ho capito tutto. Ancora oggi mi chiedo cosa penserebbe, del mio modo di affrontare le cose, chi progetta CPU per mestiere. Non so nemmeno come le avrebbe fatte diversamente. E nemmeno so come funzionino davvero, fino in fondo, i processori che esistevano già, o come chi li ha progettati abbia affrontato e risolto i problemi che ho incontrato io. A dire il vero, su tutto questo ho fatto ben poche ricerche. Volevo imparare per conto mio. Volevo essere io a insegnarmi queste cose. Volevo imbattermi nei problemi e capire come risolverli con la mia testa. Spero un giorno di usare quello che ho imparato per sviluppare un’architettura più matura, ma per adesso ho proprio bisogno di staccare un po’. Mi fa male il cervello. E poi ho ancora una GPU da progettare.

Scusami tanto per l'errore di traduzione; solo ho usato un machina per il traduzione. Sono in mal state oggi e molto stanco. Probabilmente devo tradurro proprio a domani, dopo dormirò. Parlo italiano, ma questo proggetto e un po complicato per me...
