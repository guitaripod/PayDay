import Foundation

/// Invoices in the national formats of Italy, Poland and Mexico, made up for the tests: no name or number in them
/// belongs to anyone, and every amount adds up.
enum NationalSamples {
    /// An architect's invoice: a share for the pension fund, fees advanced for the client without VAT, the stamp duty
    /// those bring along, and income tax the client keeps back.
    static let italianProfessional = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <p:FatturaElettronica versione="FPR12" xmlns:p="http://ivaservizi.agenziaentrate.gov.it/docs/xsd/fatture/v1.2">
      <FatturaElettronicaHeader>
        <DatiTrasmissione>
          <IdTrasmittente><IdPaese>IT</IdPaese><IdCodice>01234567890</IdCodice></IdTrasmittente>
          <ProgressivoInvio>00038</ProgressivoInvio><FormatoTrasmissione>FPR12</FormatoTrasmissione>
          <CodiceDestinatario>ABC1234</CodiceDestinatario>
        </DatiTrasmissione>
        <CedentePrestatore>
          <DatiAnagrafici>
            <IdFiscaleIVA><IdPaese>IT</IdPaese><IdCodice>01234567890</IdCodice></IdFiscaleIVA>
            <CodiceFiscale>FRRGLI80A41L219X</CodiceFiscale>
            <Anagrafica><Nome>Giulia</Nome><Cognome>Ferrante</Cognome><Titolo>Arch.</Titolo></Anagrafica>
            <RegimeFiscale>RF01</RegimeFiscale>
          </DatiAnagrafici>
          <Sede><Indirizzo>Via dei Mille</Indirizzo><NumeroCivico>14</NumeroCivico><CAP>10123</CAP><Comune>Torino</Comune><Provincia>TO</Provincia><Nazione>IT</Nazione></Sede>
          <Contatti><Telefono>0110000000</Telefono><Email>studio@ferrante.example</Email></Contatti>
        </CedentePrestatore>
        <CessionarioCommittente>
          <DatiAnagrafici>
            <IdFiscaleIVA><IdPaese>IT</IdPaese><IdCodice>09876543210</IdCodice></IdFiscaleIVA>
            <CodiceFiscale>09876543210</CodiceFiscale>
            <Anagrafica><Denominazione>Cantina Colle Alto S.r.l.</Denominazione></Anagrafica>
          </DatiAnagrafici>
          <Sede><Indirizzo>Strada Vigne 2</Indirizzo><CAP>12051</CAP><Comune>Alba</Comune><Provincia>CN</Provincia><Nazione>IT</Nazione></Sede>
        </CessionarioCommittente>
      </FatturaElettronicaHeader>
      <FatturaElettronicaBody>
        <DatiGenerali>
          <DatiGeneraliDocumento>
            <TipoDocumento>TD01</TipoDocumento><Divisa>EUR</Divisa><Data>2026-12-15</Data><Numero>38/2026</Numero>
            <DatiRitenuta><TipoRitenuta>RT01</TipoRitenuta><ImportoRitenuta>620.00</ImportoRitenuta><AliquotaRitenuta>20.00</AliquotaRitenuta><CausalePagamento>A</CausalePagamento></DatiRitenuta>
            <DatiBollo><BolloVirtuale>SI</BolloVirtuale><ImportoBollo>2.00</ImportoBollo></DatiBollo>
            <DatiCassaPrevidenziale><TipoCassa>TC04</TipoCassa><AlCassa>4.00</AlCassa><ImportoContributoCassa>124.00</ImportoContributoCassa><ImponibileCassa>3100.00</ImponibileCassa><AliquotaIVA>22.00</AliquotaIVA></DatiCassaPrevidenziale>
            <ImportoTotaleDocumento>4025.28</ImportoTotaleDocumento>
            <Causale>Ristrutturazione della cantina</Causale><Causale>seconda fase</Causale>
          </DatiGeneraliDocumento>
          <DatiOrdineAcquisto><IdDocumento>ORD-77</IdDocumento><CodiceCUP>B31C26000010005</CodiceCUP><CodiceCIG>Z1A2B3C4D5</CodiceCIG></DatiOrdineAcquisto>
        </DatiGenerali>
        <DatiBeniServizi>
          <DettaglioLinee><NumeroLinea>1</NumeroLinea><Descrizione>Progetto esecutivo</Descrizione><Quantita>1.00</Quantita><PrezzoUnitario>2500.00</PrezzoUnitario><PrezzoTotale>2500.00</PrezzoTotale><AliquotaIVA>22.00</AliquotaIVA></DettaglioLinee>
          <DettaglioLinee><NumeroLinea>2</NumeroLinea><Descrizione>Direzione lavori</Descrizione><Quantita>8.00</Quantita><UnitaMisura>ore</UnitaMisura><PrezzoUnitario>75.00</PrezzoUnitario><PrezzoTotale>600.00</PrezzoTotale><AliquotaIVA>22.00</AliquotaIVA></DettaglioLinee>
          <DettaglioLinee><NumeroLinea>3</NumeroLinea><Descrizione>Rif. incarico del 3 novembre 2026</Descrizione><PrezzoUnitario>0.00</PrezzoUnitario><PrezzoTotale>0.00</PrezzoTotale><AliquotaIVA>22.00</AliquotaIVA></DettaglioLinee>
          <DettaglioLinee><NumeroLinea>4</NumeroLinea><Descrizione>Diritti comunali anticipati</Descrizione><Quantita>1.00</Quantita><PrezzoUnitario>90.00</PrezzoUnitario><PrezzoTotale>90.00</PrezzoTotale><AliquotaIVA>0.00</AliquotaIVA><Natura>N1</Natura></DettaglioLinee>
          <DatiRiepilogo><AliquotaIVA>22.00</AliquotaIVA><ImponibileImporto>3224.00</ImponibileImporto><Imposta>709.28</Imposta><EsigibilitaIVA>I</EsigibilitaIVA></DatiRiepilogo>
          <DatiRiepilogo><AliquotaIVA>0.00</AliquotaIVA><Natura>N1</Natura><ImponibileImporto>90.00</ImponibileImporto><Imposta>0.00</Imposta><RiferimentoNormativo>Escluse art. 15 DPR 633/72</RiferimentoNormativo></DatiRiepilogo>
        </DatiBeniServizi>
        <DatiPagamento>
          <CondizioniPagamento>TP02</CondizioniPagamento>
          <DettaglioPagamento><Beneficiario>Giulia Ferrante</Beneficiario><ModalitaPagamento>MP05</ModalitaPagamento><DataScadenzaPagamento>2027-01-14</DataScadenzaPagamento><ImportoPagamento>3405.28</ImportoPagamento><IBAN>IT60X0542811101000000123456</IBAN><BIC>BLOPIT22XXX</BIC></DettaglioPagamento>
        </DatiPagamento>
        <Allegati><NomeAttachment>tavola</NomeAttachment><FormatoAttachment>PDF</FormatoAttachment><DescrizioneAttachment>Tavola 3</DescrizioneAttachment><Attachment>JVBERi0xLjcK</Attachment></Allegati>
      </FatturaElettronicaBody>
    </p:FatturaElettronica>
    """#

    /// One file to a town hall with an invoice whose VAT the town pays itself, and a credit note written below zero.
    static let italianPublicBatch = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <ns3:FatturaElettronica versione="FPA12" xmlns:ns3="http://ivaservizi.agenziaentrate.gov.it/docs/xsd/fatture/v1.2">
      <FatturaElettronicaHeader>
        <DatiTrasmissione><FormatoTrasmissione>FPA12</FormatoTrasmissione><CodiceDestinatario>UF1234</CodiceDestinatario></DatiTrasmissione>
        <CedentePrestatore>
          <DatiAnagrafici><IdFiscaleIVA><IdPaese>IT</IdPaese><IdCodice>01234567890</IdCodice></IdFiscaleIVA><Anagrafica><Denominazione>Officina Verdi S.n.c.</Denominazione></Anagrafica><RegimeFiscale>RF01</RegimeFiscale></DatiAnagrafici>
          <Sede><Indirizzo>Via Po 3</Indirizzo><CAP>44121</CAP><Comune>Ferrara</Comune><Provincia>FE</Provincia><Nazione>IT</Nazione></Sede>
        </CedentePrestatore>
        <CessionarioCommittente><DatiAnagrafici><CodiceFiscale>80000000381</CodiceFiscale><Anagrafica><Denominazione>Comune di Borgo Alto</Denominazione></Anagrafica></DatiAnagrafici></CessionarioCommittente>
      </FatturaElettronicaHeader>
      <FatturaElettronicaBody>
        <DatiGenerali><DatiGeneraliDocumento><TipoDocumento>TD01</TipoDocumento><Divisa>EUR</Divisa><Data>2026-12-01</Data><Numero>114/PA</Numero><ImportoTotaleDocumento>1220.00</ImportoTotaleDocumento></DatiGeneraliDocumento></DatiGenerali>
        <DatiBeniServizi>
          <DettaglioLinee><NumeroLinea>1</NumeroLinea><Descrizione>Manutenzione scuolabus</Descrizione><PrezzoUnitario>1000.00</PrezzoUnitario><PrezzoTotale>1000.00</PrezzoTotale><AliquotaIVA>22.00</AliquotaIVA></DettaglioLinee>
          <DatiRiepilogo><AliquotaIVA>22.00</AliquotaIVA><ImponibileImporto>1000.00</ImponibileImporto><Imposta>220.00</Imposta><EsigibilitaIVA>S</EsigibilitaIVA></DatiRiepilogo>
        </DatiBeniServizi>
        <DatiPagamento><CondizioniPagamento>TP02</CondizioniPagamento><DettaglioPagamento><ModalitaPagamento>MP05</ModalitaPagamento><DataRiferimentoTerminiPagamento>2026-12-01</DataRiferimentoTerminiPagamento><GiorniTerminiPagamento>30</GiorniTerminiPagamento><ImportoPagamento>1000.00</ImportoPagamento><IBAN>IT60X0542811101000000123456</IBAN></DettaglioPagamento></DatiPagamento>
      </FatturaElettronicaBody>
      <FatturaElettronicaBody>
        <DatiGenerali>
          <DatiGeneraliDocumento><TipoDocumento>TD04</TipoDocumento><Divisa>EUR</Divisa><Data>2026-12-02</Data><Numero>115/PA</Numero><ImportoTotaleDocumento>-122.00</ImportoTotaleDocumento></DatiGeneraliDocumento>
          <DatiFattureCollegate><IdDocumento>98/PA</IdDocumento></DatiFattureCollegate>
        </DatiGenerali>
        <DatiBeniServizi>
          <DettaglioLinee><NumeroLinea>1</NumeroLinea><Descrizione>Storno filtro</Descrizione><PrezzoUnitario>-100.00</PrezzoUnitario><PrezzoTotale>-100.00</PrezzoTotale><AliquotaIVA>22.00</AliquotaIVA></DettaglioLinee>
          <DatiRiepilogo><AliquotaIVA>22.00</AliquotaIVA><ImponibileImporto>-100.00</ImponibileImporto><Imposta>-22.00</Imposta></DatiRiepilogo>
        </DatiBeniServizi>
      </FatturaElettronicaBody>
    </ns3:FatturaElettronica>
    """#

    /// The short form for small amounts, which names prices with their VAT and no total.
    static let italianSimplified = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <p:FatturaElettronicaSemplificata versione="FSM10" xmlns:p="http://ivaservizi.agenziaentrate.gov.it/docs/xsd/fatture/v1.0">
      <FatturaElettronicaHeader>
        <DatiTrasmissione><FormatoTrasmissione>FSM10</FormatoTrasmissione><CodiceDestinatario>0000000</CodiceDestinatario></DatiTrasmissione>
        <CedentePrestatore><IdFiscaleIVA><IdPaese>IT</IdPaese><IdCodice>01234567890</IdCodice></IdFiscaleIVA><Denominazione>Bar Centrale di Neri Ugo</Denominazione><Sede><Indirizzo>Piazza Grande 1</Indirizzo><CAP>41121</CAP><Comune>Modena</Comune><Provincia>MO</Provincia><Nazione>IT</Nazione></Sede><RegimeFiscale>RF01</RegimeFiscale></CedentePrestatore>
        <CessionarioCommittente><IdentificativiFiscali><IdFiscaleIVA><IdPaese>IT</IdPaese><IdCodice>09876543210</IdCodice></IdFiscaleIVA></IdentificativiFiscali></CessionarioCommittente>
      </FatturaElettronicaHeader>
      <FatturaElettronicaBody>
        <DatiGenerali><DatiGeneraliDocumento><TipoDocumento>TD07</TipoDocumento><Divisa>EUR</Divisa><Data>2026-12-11</Data><Numero>S-9</Numero></DatiGeneraliDocumento></DatiGenerali>
        <DatiBeniServizi><Descrizione>Pranzo di lavoro</Descrizione><Importo>66.00</Importo><DatiIVA><Imposta>6.00</Imposta><Aliquota>10.00</Aliquota></DatiIVA></DatiBeniServizi>
        <DatiBeniServizi><Descrizione>Vino</Descrizione><Importo>24.40</Importo><DatiIVA><Imposta>4.40</Imposta><Aliquota>22.00</Aliquota></DatiIVA></DatiBeniServizi>
      </FatturaElettronicaBody>
    </p:FatturaElettronicaSemplificata>
    """#

    /// A Polish invoice in two rates, of which 1,000 was paid on account.
    static let polish = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <Faktura xmlns="http://crd.gov.pl/wzor/2025/06/25/13775/">
      <Naglowek><KodFormularza kodSystemowy="FA (3)" wersjaSchemy="1-0E">FA</KodFormularza><WariantFormularza>3</WariantFormularza><DataWytworzeniaFa>2026-12-10T09:30:00Z</DataWytworzeniaFa></Naglowek>
      <Podmiot1>
        <DaneIdentyfikacyjne><NIP>1234563218</NIP><Nazwa>Pracownia Stolarska Dąb sp. z o.o.</Nazwa></DaneIdentyfikacyjne>
        <Adres><KodKraju>PL</KodKraju><AdresL1>ul. Leśna 12</AdresL1><AdresL2>30-001 Kraków</AdresL2></Adres>
        <DaneKontaktowe><Email>biuro@dab.example</Email><Telefon>120000000</Telefon></DaneKontaktowe>
      </Podmiot1>
      <Podmiot2>
        <DaneIdentyfikacyjne><NIP>5260001246</NIP><Nazwa>Kawiarnia Pod Lipą</Nazwa></DaneIdentyfikacyjne>
        <Adres><KodKraju>PL</KodKraju><AdresL1>Rynek 4</AdresL1><AdresL2>32-020 Wieliczka</AdresL2></Adres><NrKlienta>K-19</NrKlienta>
      </Podmiot2>
      <Fa>
        <KodWaluty>PLN</KodWaluty><P_1>2026-12-10</P_1><P_1M>Kraków</P_1M><P_2>FV/2026/12/07</P_2><P_6>2026-12-09</P_6>
        <P_13_1>2000.00</P_13_1><P_14_1>460.00</P_14_1><P_13_2>500.00</P_13_2><P_14_2>40.00</P_14_2><P_15>3000.00</P_15>
        <Adnotacje><P_16>2</P_16><P_17>2</P_17><P_18>2</P_18><P_18A>1</P_18A><Zwolnienie><P_19N>1</P_19N></Zwolnienie><P_23>2</P_23></Adnotacje>
        <RodzajFaktury>VAT</RodzajFaktury>
        <DodatkowyOpis><Klucz>Zlecenie</Klucz><Wartosc>Z-55</Wartosc></DodatkowyOpis>
        <FaWiersz><NrWierszaFa>1</NrWierszaFa><P_7>Stół dębowy</P_7><P_8A>szt.</P_8A><P_8B>1</P_8B><P_9A>2100.00</P_9A><P_10>100.00</P_10><P_11>2000.00</P_11><P_12>23</P_12></FaWiersz>
        <FaWiersz><NrWierszaFa>2</NrWierszaFa><P_7>Montaż zabudowy</P_7><P_8A>usł.</P_8A><P_8B>1</P_8B><P_9A>500.00</P_9A><P_11>500.00</P_11><P_12>8</P_12></FaWiersz>
        <Platnosc>
          <ZnacznikZaplatyCzesciowej>1</ZnacznikZaplatyCzesciowej><ZaplataCzesciowa><KwotaZaplatyCzesciowej>1000.00</KwotaZaplatyCzesciowej><DataZaplatyCzesciowej>2026-12-01</DataZaplatyCzesciowej></ZaplataCzesciowa>
          <TerminPlatnosci><Termin>2026-12-24</Termin></TerminPlatnosci><FormaPlatnosci>6</FormaPlatnosci>
          <RachunekBankowy><NrRB>61 1090 1014 0000 0712 1981 2874</NrRB><SWIFT>WBKPPLPP</SWIFT></RachunekBankowy>
        </Platnosc>
        <WarunkiTransakcji><Zamowienia><NrZamowienia>ZAM/31</NrZamowienia></Zamowienia></WarunkiTransakcji>
      </Fa>
      <Stopka><Informacje><StopkaFaktury>Dziękujemy za zakupy</StopkaFaktury></Informacje><Rejestry><KRS>0000123456</KRS><REGON>123456785</REGON></Rejestry></Stopka>
    </Faktura>
    """#

    /// A Polish correction, which repeats the line as it was before it states the new one.
    static let polishCorrection = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <Faktura xmlns="http://crd.gov.pl/wzor/2025/06/25/13775/">
      <Naglowek><KodFormularza kodSystemowy="FA (3)" wersjaSchemy="1-0E">FA</KodFormularza></Naglowek>
      <Podmiot1><DaneIdentyfikacyjne><NIP>1234563218</NIP><Nazwa>Pracownia Stolarska Dąb sp. z o.o.</Nazwa></DaneIdentyfikacyjne></Podmiot1>
      <Podmiot2><DaneIdentyfikacyjne><NIP>5260001246</NIP><Nazwa>Kawiarnia Pod Lipą</Nazwa></DaneIdentyfikacyjne></Podmiot2>
      <Fa>
        <KodWaluty>PLN</KodWaluty><P_1>2026-12-14</P_1><P_2>FK/2026/12/01</P_2><P_13_1>-200.00</P_13_1><P_14_1>-46.00</P_14_1><P_15>-246.00</P_15>
        <Adnotacje><P_16>2</P_16><P_17>2</P_17><P_18>2</P_18><P_18A>2</P_18A></Adnotacje>
        <RodzajFaktury>KOR</RodzajFaktury><PrzyczynaKorekty>Rabat za opóźnienie</PrzyczynaKorekty>
        <DaneFaKorygowanej><DataWystFaKorygowanej>2026-12-10</DataWystFaKorygowanej><NrFaKorygowanej>FV/2026/12/07</NrFaKorygowanej></DaneFaKorygowanej>
        <FaWiersz><NrWierszaFa>1</NrWierszaFa><P_7>Stół dębowy</P_7><P_8B>1</P_8B><P_9A>2000.00</P_9A><P_11>2000.00</P_11><P_12>23</P_12><StanPrzed>1</StanPrzed></FaWiersz>
        <FaWiersz><NrWierszaFa>1</NrWierszaFa><P_7>Stół dębowy</P_7><P_8B>1</P_8B><P_9A>1800.00</P_9A><P_11>1800.00</P_11><P_12>23</P_12></FaWiersz>
      </Fa>
    </Faktura>
    """#

    /// A hotel's invoice in Mexico: the special tax on drinks, the state's tax on nights, and income tax kept back.
    static let mexican = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/4" Version="4.0" Serie="H" Folio="2107" Fecha="2026-12-12T11:20:00" FormaPago="99" MetodoPago="PPD" SubTotal="3100.00" Moneda="MXN" Total="3656.53" TipoDeComprobante="I" Exportacion="01" LugarExpedicion="68000" CondicionesDePago="15 días">
      <cfdi:CfdiRelacionados TipoRelacion="04"><cfdi:CfdiRelacionado UUID="11111111-2222-4333-8444-555555555555"/></cfdi:CfdiRelacionados>
      <cfdi:Emisor Rfc="HPA010101AA1" Nombre="HOTEL PATIO AZUL" RegimenFiscal="626"/>
      <cfdi:Receptor Rfc="DLM020202BB2" Nombre="DISEÑO LUNA MORENA" DomicilioFiscalReceptor="06700" RegimenFiscalReceptor="601" UsoCFDI="G03"/>
      <cfdi:Conceptos>
        <cfdi:Concepto ClaveProdServ="90111800" NoIdentificacion="HAB-2" Cantidad="2" ClaveUnidad="E48" Unidad="Noche" Descripcion="Hospedaje,&#10; habitación doble" ValorUnitario="1500.00" Importe="3000.00" ObjetoImp="02">
          <cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Base="3000.00" Impuesto="002" TipoFactor="Tasa" TasaOCuota="0.160000" Importe="480.00"/></cfdi:Traslados></cfdi:Impuestos>
        </cfdi:Concepto>
        <cfdi:Concepto ClaveProdServ="50202300" Cantidad="1" ClaveUnidad="H87" Descripcion="Bebidas" ValorUnitario="100.00" Importe="100.00" ObjetoImp="02">
          <cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Base="100.00" Impuesto="003" TipoFactor="Tasa" TasaOCuota="0.080000" Importe="8.00"/><cfdi:Traslado Base="108.00" Impuesto="002" TipoFactor="Tasa" TasaOCuota="0.160000" Importe="17.28"/></cfdi:Traslados></cfdi:Impuestos>
        </cfdi:Concepto>
      </cfdi:Conceptos>
      <cfdi:Impuestos TotalImpuestosRetenidos="38.75" TotalImpuestosTrasladados="505.28">
        <cfdi:Retenciones><cfdi:Retencion Impuesto="001" Importe="38.75"/></cfdi:Retenciones>
        <cfdi:Traslados><cfdi:Traslado Base="100.00" Impuesto="003" TipoFactor="Tasa" TasaOCuota="0.080000" Importe="8.00"/><cfdi:Traslado Base="3108.00" Impuesto="002" TipoFactor="Tasa" TasaOCuota="0.160000" Importe="497.28"/></cfdi:Traslados>
      </cfdi:Impuestos>
      <cfdi:Complemento>
        <implocal:ImpuestosLocales xmlns:implocal="http://www.sat.gob.mx/implocal" version="1.0" TotaldeRetenciones="0.00" TotaldeTraslados="90.00"><implocal:TrasladosLocales ImpLocTrasladado="ISH" TasadeTraslado="3.00" Importe="90.00"/></implocal:ImpuestosLocales>
        <tfd:TimbreFiscalDigital xmlns:tfd="http://www.sat.gob.mx/TimbreFiscalDigital" Version="1.1" UUID="AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE" FechaTimbrado="2026-12-12T11:21:03"/>
      </cfdi:Complemento>
    </cfdi:Comprobante>
    """#

    /// The receipt for a payment of two invoices, whose own total is zero by law.
    static let mexicanReceipt = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/4" xmlns:pago20="http://www.sat.gob.mx/Pagos20" Version="4.0" Folio="88" Fecha="2026-12-18T10:00:00" SubTotal="0" Moneda="XXX" Total="0" TipoDeComprobante="P" Exportacion="01" LugarExpedicion="68000">
      <cfdi:Emisor Rfc="HPA010101AA1" Nombre="HOTEL PATIO AZUL" RegimenFiscal="626"/>
      <cfdi:Receptor Rfc="DLM020202BB2" Nombre="DISEÑO LUNA MORENA" DomicilioFiscalReceptor="06700" RegimenFiscalReceptor="601" UsoCFDI="CP01"/>
      <cfdi:Conceptos><cfdi:Concepto ClaveProdServ="84111506" Cantidad="1" ClaveUnidad="ACT" Descripcion="Pago" ValorUnitario="0" Importe="0" ObjetoImp="01"/></cfdi:Conceptos>
      <cfdi:Complemento>
        <pago20:Pagos Version="2.0"><pago20:Totales MontoTotalPagos="4000.00"/>
          <pago20:Pago FechaPago="2026-12-17T12:00:00" FormaDePagoP="03" MonedaP="MXN" TipoCambioP="1" Monto="4000.00">
            <pago20:DoctoRelacionado IdDocumento="AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE" Serie="H" Folio="2107" MonedaDR="MXN" NumParcialidad="1" ImpSaldoAnt="3656.53" ImpPagado="3656.53" ImpSaldoInsoluto="0.00"/>
            <pago20:DoctoRelacionado IdDocumento="FFFFFFFF-BBBB-4CCC-8DDD-EEEEEEEEEEEE" MonedaDR="MXN" NumParcialidad="2" ImpSaldoAnt="1000.00" ImpPagado="343.47" ImpSaldoInsoluto="656.53"/>
          </pago20:Pago>
        </pago20:Pagos>
      </cfdi:Complemento>
    </cfdi:Comprobante>
    """#

    /// The version of 2012, whose attributes start with a small letter and whose taxes have names.
    static let mexicanFromTheOldDays = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/3" version="3.2" folio="12" fecha="2014-05-02T09:00:00" formaDePago="Pago en una sola exhibición" subTotal="200.00" descuento="20.00" total="208.80" tipoDeComprobante="ingreso" metodoDePago="Efectivo" LugarExpedicion="Oaxaca">
      <cfdi:Emisor rfc="HPA010101AA1" nombre="HOTEL PATIO AZUL"/>
      <cfdi:Receptor rfc="DLM020202BB2" nombre="DISEÑO LUNA MORENA"/>
      <cfdi:Conceptos><cfdi:Concepto cantidad="4" unidad="pieza" descripcion="Desayuno" valorUnitario="50.00" importe="200.00"/></cfdi:Conceptos>
      <cfdi:Impuestos totalImpuestosTrasladados="28.80"><cfdi:Traslados><cfdi:Traslado impuesto="IVA" tasa="16.00" importe="28.80"/></cfdi:Traslados></cfdi:Impuestos>
    </cfdi:Comprobante>
    """#
}
