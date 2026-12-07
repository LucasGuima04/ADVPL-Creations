#Include "TOTVS.CH"

/*/{Protheus.doc} FXBOL002
Boleto Itau (341) automatico, sem tela, para o painel de documentos por carga
(ZPAINFAT). Reproduz o boleto do IMPRIMEBOL (TOTVS IP) e grava os mesmos
controles que ele grava, para os dois conviverem:

  SEE  EE_FAXATU                         contador do nosso numero (mesmo do IMPRIMEBOL)
  SE1  E1_NUMBCO, E1_PORTADO,
       E1_AGEDEP, E1_CONTA, E1_ZZDVNN    nosso numero, portador e DV no titulo
  ZB6  uma linha por titulo              registro do nosso numero (TOTVS IP)

  Nao grava E1_BOLIMP: com "S" o IMPRIMEBOL deixa de listar o titulo.

Regras:
  - titulo que ja tem nosso numero REAPROVEITA o numero (nunca gera outro)
  - valor  = saldo - decrescimo - desconto financeiro (E1_DESCFIN %)
  - juros  = E1_VALJUR; senao E1_PORCJUR; senao % ao mes da configuracao / 30
  - multa  = % da configuracao sobre o valor
  - nosso numero impresso como carteira/numero-DV (ex.: 109/00120359-1)

O calculo do codigo de barras, da linha digitavel e dos digitos (modulo 10 e 11)
veio do FXBOL001 (BMTEC), reduzido ao Itau. As funcoes de la sao Static e nao
podem ser chamadas de outro fonte, por isso estao copiadas aqui.

Ponto de entrada unico: U_FXBOL002A
@author Lucas Guimaraes
@since 09/11/2026
/*/

//-- aBanco
#Define BCO_COD     1
#Define BCO_AGE     2
#Define BCO_CTA     3
#Define BCO_DVCTA   4      // DAC da conta (modulo 10 de agencia + conta)
#Define BCO_SUBC    5
#Define BCO_CART    6
#Define BCO_LOGO    7
#Define BCO_RECSEE  8      // registro da SEE (contador do nosso numero)
#Define TAM_BCO     8

//-- aTitulo
#Define TIT_NUM     1      // prefixo + numero + parcela
#Define TIT_EMISSAO 2      // data
#Define TIT_VENCTO  3      // data
#Define TIT_VALOR   4
#Define TIT_NNUM    5      // nosso numero, 8 digitos
#Define TIT_DVNNUM  6      // DV do nosso numero
#Define TIT_CODBAR  7      // 44 digitos
#Define TIT_LINDIG  8      // linha digitavel formatada
#Define TIT_MSGS    9      // linhas de instrucao
#Define TAM_TIT     9

//-- aFont
#Define FNT_ROTULO  1
#Define FNT_VALOR   2
#Define FNT_BANCO   3
#Define FNT_LINDIG  4

/*/{Protheus.doc} FXBOL002A
Imprime os boletos dos titulos informados no objeto de impressao recebido.
@type User Function
@param oPrinter, Object,  FWMSPrinter ja criado (todos os boletos no mesmo PDF)
@param aRecs,    Array,   RECNOs da SE1 a imprimir
@param aCfg,     Array,   {Banco, Agencia, Conta, SubConta, Carteira, Logo, % Multa, % Juros ao mes, Usuario}
@param aLog,     Array,   mensagens de retorno (por referencia)
@return Numeric, quantidade de boletos impressos
/*/
User Function FXBOL002A(oPrinter, aRecs, aCfg, aLog)

    Local aBanco  := {}
    Local aTitulo := {}
    Local aFont   := {}
    Local nQtd    := 0
    Local nValor  := 0
    Local nJuros  := 0
    Local nMulta  := 0
    Local cNNum   := ""
    Local cTit    := ""
    Local nI      := 0

    Default aLog := {}

    If ValType(aCfg) <> "A" .Or. Len(aCfg) < 9
        aAdd(aLog, "Boleto: configuracao incompleta (compilar juntos o ZPAINFAT.prw e o FXBOL002.prw).")
        Return 0
    EndIf

    If !_BAuBanco(@aBanco, aCfg, @aLog)
        Return 0
    EndIf

    aFont := { TFont():New("Arial", , 06, , .F., , , , .T., .F.), ;     // rotulos
               TFont():New("Arial", , 08, , .T., , , , .T., .F.), ;     // valores
               TFont():New("Arial", , 16, , .T., , , , .T., .F.), ;     // 341-7
               TFont():New("Arial", , 10, , .T., , , , .T., .F.) }      // linha digitavel

    For nI := 1 To Len(aRecs)

        SE1->(DbGoTo(aRecs[nI]))
        If SE1->(Eof()) .Or. SE1->(Deleted())
            Loop
        EndIf

        cTit := AllTrim(SE1->E1_PREFIXO) + "/" + AllTrim(SE1->E1_NUM) + ;
                IIf(Empty(SE1->E1_PARCELA), "", "-" + AllTrim(SE1->E1_PARCELA))

        //-- Valor igual ao do IMPRIMEBOL: saldo - decrescimo - desconto financeiro
        nValor := Round(SE1->E1_SALDO - SE1->E1_DECRESC - (SE1->E1_VALOR * SE1->E1_DESCFIN / 100), 2)

        If SE1->E1_SALDO <= 0 .Or. nValor <= 0
            aAdd(aLog, "Boleto: titulo " + cTit + " sem saldo a cobrar - ignorado.")
            Loop
        EndIf

        If !Empty(SE1->E1_PORTADO) .And. !(AllTrim(SE1->E1_PORTADO) == aBanco[BCO_COD])
            aAdd(aLog, "Boleto: titulo " + cTit + " esta no portador " + AllTrim(SE1->E1_PORTADO) + " - ignorado.")
            Loop
        EndIf

        //-- Nosso numero: reaproveita o existente ou pega o proximo da SEE
        cNNum := _BAuNossoNum(aBanco)
        If Empty(cNNum)
            aAdd(aLog, "Boleto: nao foi possivel obter nosso numero para o titulo " + cTit + ".")
            Loop
        EndIf

        aTitulo := Array(TAM_TIT)
        aTitulo[TIT_NUM]     := AllTrim(SE1->E1_PREFIXO + SE1->E1_NUM + SE1->E1_PARCELA)
        aTitulo[TIT_EMISSAO] := SE1->E1_EMISSAO
        aTitulo[TIT_VENCTO]  := SE1->E1_VENCTO
        aTitulo[TIT_VALOR]   := nValor
        aTitulo[TIT_NNUM]    := Right(cNNum, 8)
        aTitulo[TIT_DVNNUM]  := BolMod10(aBanco[BCO_AGE] + aBanco[BCO_CTA] + aBanco[BCO_CART] + aTitulo[TIT_NNUM])

        //-- Controles que o IMPRIMEBOL grava
        _BAuGrava(aBanco, cNNum, aTitulo[TIT_DVNNUM], aCfg[9])

        //-- Instrucoes (por titulo)
        nJuros := SE1->E1_VALJUR
        If nJuros <= 0 .And. SE1->E1_PORCJUR > 0
            nJuros := Round(nValor * SE1->E1_PORCJUR / 100, 2)
        EndIf
        If nJuros <= 0
            nJuros := Round(nValor * aCfg[8] / 100 / 30, 2)
        EndIf
        nMulta := Round(nValor * aCfg[7] / 100, 2)

        aTitulo[TIT_MSGS] := {}
        If nJuros > 0
            aAdd(aTitulo[TIT_MSGS], "Apos Vencimento Cobrar Juros ao dia R$ " + AllTrim(Transform(nJuros, "@E 999,999,999.99")))
        EndIf
        If nMulta > 0
            aAdd(aTitulo[TIT_MSGS], "Cobrar multa de R$ " + AllTrim(Transform(nMulta, "@E 999,999,999.99")))
        EndIf
        aAdd(aTitulo[TIT_MSGS], "NAO DISPENSAR JUROS")
        aAdd(aTitulo[TIT_MSGS], "PROTESTAR 5 DIAS APOS O VENCIMENTO")

        aTitulo[TIT_CODBAR] := _BolCodBar(aBanco, aTitulo)
        aTitulo[TIT_LINDIG] := _BolLinDig(aTitulo[TIT_CODBAR])

        _BolImpTit(oPrinter, aBanco, _BAuSacado(), aTitulo, aFont)
        nQtd++
    Next nI

Return nQtd

//=================================================================
// BANCO, NOSSO NUMERO E GRAVACOES
//=================================================================

/*/ Monta aBanco a partir da configuracao e localiza a SEE da conta /*/
Static Function _BAuBanco(aBanco, aCfg, aLog)

    Local cKey := xFilial("SEE") + PadR(aCfg[1], TamSX3("EE_CODIGO")[1]) + PadR(aCfg[2], TamSX3("EE_AGENCIA")[1]) + ;
                  PadR(aCfg[3], TamSX3("EE_CONTA")[1]) + PadR(aCfg[4], TamSX3("EE_SUBCTA")[1])

    SEE->(DbSetOrder(1))
    If !SEE->(DbSeek(cKey))
        aAdd(aLog, "Boleto: parametros do banco " + aCfg[1] + " ag. " + aCfg[2] + " cc " + aCfg[3] + ;
                   " sub " + aCfg[4] + " nao encontrados na SEE.")
        Return .F.
    EndIf

    aBanco := Array(TAM_BCO)
    aBanco[BCO_COD]    := aCfg[1]
    aBanco[BCO_AGE]    := aCfg[2]
    aBanco[BCO_CTA]    := aCfg[3]
    aBanco[BCO_DVCTA]  := BolMod10(aCfg[2] + aCfg[3])
    aBanco[BCO_SUBC]   := aCfg[4]
    aBanco[BCO_CART]   := aCfg[5]
    aBanco[BCO_LOGO]   := aCfg[6]
    aBanco[BCO_RECSEE] := SEE->(RecNo())

Return .T.

/*/ Nosso numero do titulo posicionado na SE1 (15 posicoes, como o IMPRIMEBOL grava).
    Reaproveita o existente; senao pega o proximo da SEE. /*/
Static Function _BAuNossoNum(aBanco)

    Local cNNum := AllTrim(SE1->E1_NUMBCO)

    //-- Ja tem nosso numero (IMPRIMEBOL ou esta rotina): usa o MESMO numero,
    //-- para o banco nao receber dois registros do mesmo titulo
    If !Empty(cNNum)
        Return cNNum
    EndIf

    SEE->(DbGoTo(aBanco[BCO_RECSEE]))
    If SEE->(Eof())
        Return ""
    EndIf

    //-- Trava ANTES de ler: se alguem gerar boleto ao mesmo tempo pelo
    //-- IMPRIMEBOL, cada um recebe um numero diferente
    RecLock("SEE", .F.)
        cNNum := StrZero(Val(SEE->EE_FAXATU), TamSX3("E1_NUMBCO")[1])
        SEE->EE_FAXATU := Soma1(SEE->EE_FAXATU)
    SEE->(MsUnlock())

Return cNNum

/*/ Grava no titulo e na ZB6 o que o IMPRIMEBOL grava ao gerar um boleto.
    So grava o que estiver faltando ou diferente. /*/
Static Function _BAuGrava(aBanco, cNNum, cDVNN, cUser)

    Local lDVNN := SE1->(FieldPos("E1_ZZDVNN")) > 0
    Local cAls  := ""
    Local cQry  := ""
    Local lTem  := .F.

    //-- SE1: sem agencia/conta o IMPRIMEBOL nao lista o titulo
    //-- (comparacao exata com ==; o <> do AdvPL considera iguais textos que so comecam igual)
    If !(AllTrim(SE1->E1_NUMBCO) == cNNum) .Or. !(AllTrim(SE1->E1_PORTADO) == aBanco[BCO_COD]) .Or. ;
       !(AllTrim(SE1->E1_AGEDEP) == aBanco[BCO_AGE]) .Or. !(AllTrim(SE1->E1_CONTA) == aBanco[BCO_CTA]) .Or. ;
       (lDVNN .And. !(AllTrim(SE1->E1_ZZDVNN) == cDVNN))

        RecLock("SE1", .F.)
            SE1->E1_NUMBCO  := cNNum
            SE1->E1_PORTADO := aBanco[BCO_COD]
            SE1->E1_AGEDEP  := aBanco[BCO_AGE]
            SE1->E1_CONTA   := aBanco[BCO_CTA]
            If lDVNN
                SE1->E1_ZZDVNN := cDVNN
            EndIf
        SE1->(MsUnlock())
    EndIf

    //-- ZB6: uma linha por titulo e banco
    If !AliasInDic("ZB6")
        Return
    EndIf

    cAls := GetNextAlias()
    cQry := " SELECT COUNT(*) AS QTD FROM " + RetSqlName("ZB6")
    cQry += "  WHERE ZB6_FILIAL = '" + xFilial("ZB6") + "' "
    cQry += "    AND ZB6_PREFIX = '" + SE1->E1_PREFIXO + "' "
    cQry += "    AND ZB6_NUM    = '" + SE1->E1_NUM + "' "
    cQry += "    AND ZB6_PARC   = '" + SE1->E1_PARCELA + "' "
    cQry += "    AND ZB6_TIPO   = '" + SE1->E1_TIPO + "' "
    cQry += "    AND ZB6_BANCO  = '" + aBanco[BCO_COD] + "' "
    cQry += "    AND D_E_L_E_T_ = ' ' "
    DbUseArea(.T., "TOPCONN", TCGenQry(,, ChangeQuery(cQry)), cAls, .F., .T.)
    lTem := (cAls)->QTD > 0
    (cAls)->(DbCloseArea())

    If !lTem
        DbSelectArea("ZB6")
        RecLock("ZB6", .T.)
            ZB6->ZB6_FILIAL := xFilial("ZB6")
            ZB6->ZB6_PREFIX := SE1->E1_PREFIXO
            ZB6->ZB6_NUM    := SE1->E1_NUM
            ZB6->ZB6_PARC   := SE1->E1_PARCELA
            ZB6->ZB6_TIPO   := SE1->E1_TIPO
            ZB6->ZB6_BANCO  := aBanco[BCO_COD]
            ZB6->ZB6_AGEN   := aBanco[BCO_AGE]
            ZB6->ZB6_CONTA  := aBanco[BCO_CTA]
            ZB6->ZB6_SUBCON := aBanco[BCO_SUBC]
            ZB6->ZB6_NUMBCO := cNNum
            ZB6->ZB6_DVNN   := cDVNN
            ZB6->ZB6_NUMBOR := SE1->E1_NUMBOR
            ZB6->ZB6_DATA   := IIf(ValType(ZB6->ZB6_DATA) == "D", dDataBase, DToS(dDataBase))
            ZB6->ZB6_USER   := cUser
        ZB6->(MsUnlock())
    EndIf

Return

/*/ Tres linhas do pagador, como no boleto do IMPRIMEBOL (endereco principal do cliente) /*/
Static Function _BAuSacado()

    Local aLin := {AllTrim(SE1->E1_NOMCLI), "", ""}

    SA1->(DbSetOrder(1))
    If SA1->(DbSeek(xFilial("SA1") + SE1->E1_CLIENTE + SE1->E1_LOJA))
        aLin[1] := AllTrim(SA1->A1_NOME) + " - " + IIf(Len(AllTrim(SA1->A1_CGC)) == 11, "CPF: ", "CNPJ: ") + AllTrim(SA1->A1_CGC)
        aLin[2] := AllTrim(SA1->A1_END) + "-" + AllTrim(SA1->A1_BAIRRO)
        aLin[3] := "CEP: " + Transform(SA1->A1_CEP, "@R 99999-999") + "  " + AllTrim(SA1->A1_MUN) + "-" + SA1->A1_EST
    EndIf

Return aLin

//=================================================================
// CODIGO DE BARRAS E LINHA DIGITAVEL (FXBOL001 / BMTEC, somente Itau)
//=================================================================

/*/ Codigo de barras de 44 digitos:
    banco(3) + moeda(1) + DV geral(1) + fator de vencimento(4) + valor(10) + campo livre(25)
    Campo livre do Itau: carteira(3) + nosso numero(8) + DV(1) + agencia(4) + conta(5) + DAC(1) + "000" /*/
Static Function _BolCodBar(aBanco, aTitulo)

    Local cFator := ""
    Local cLivre := ""
    Local cSemDV := ""

    //-- Fator de vencimento: reiniciou em 1000 no dia 22/02/2025 (BACEN)
    If aTitulo[TIT_VENCTO] >= SToD("20250222")
        cFator := StrZero(1000 + (aTitulo[TIT_VENCTO] - SToD("20250222")), 4)
    Else
        cFator := StrZero(aTitulo[TIT_VENCTO] - SToD("19971007"), 4)
    EndIf

    cLivre := aBanco[BCO_CART] + aTitulo[TIT_NNUM] + aTitulo[TIT_DVNNUM] + ;
              aBanco[BCO_AGE] + aBanco[BCO_CTA] + aBanco[BCO_DVCTA] + "000"

    cSemDV := aBanco[BCO_COD] + "9" + cFator + StrZero(Round(aTitulo[TIT_VALOR] * 100, 0), 10) + cLivre

Return Left(cSemDV, 4) + BolMod11(cSemDV) + SubStr(cSemDV, 5)

/*/ Linha digitavel: 3 campos com DV (modulo 10) + DV geral + fator e valor /*/
Static Function _BolLinDig(cCodBar)

    Local cCampo1 := Left(cCodBar, 4) + SubStr(cCodBar, 20, 5)
    Local cCampo2 := SubStr(cCodBar, 25, 10)
    Local cCampo3 := SubStr(cCodBar, 35, 10)

    cCampo1 += BolMod10(cCampo1)
    cCampo2 += BolMod10(cCampo2)
    cCampo3 += BolMod10(cCampo3)

Return Transform(cCampo1 + cCampo2 + cCampo3 + SubStr(cCodBar, 5, 1) + SubStr(cCodBar, 6, 14), ;
                 "@R 99999.99999  99999.999999  99999.999999  9  99999999999999")

/*/ Modulo 10: pesos 2 e 1 alternados da direita para a esquerda; produto > 9 soma os digitos /*/
Static Function BolMod10(cStr)

    Local nSoma := 0
    Local nPeso := 2
    Local nProd := 0
    Local nI    := 0

    For nI := Len(cStr) To 1 Step -1
        nProd := Val(SubStr(cStr, nI, 1)) * nPeso
        nSoma += IIf(nProd > 9, nProd - 9, nProd)
        nPeso := IIf(nPeso == 2, 1, 2)
    Next nI

Return AllTrim(Str(Mod(10 - Mod(nSoma, 10), 10)))

/*/ Modulo 11 do codigo de barras (Febraban): pesos 2 a 9 da direita para a
    esquerda; DV = 11 - resto, e vira 1 quando o resultado e 0, 1, 10 ou 11 /*/
Static Function BolMod11(cStr)

    Local nLen  := Len(cStr)
    Local nSoma := 0
    Local nDV   := 0
    Local nI    := 0

    For nI := 1 To nLen
        nSoma += Val(SubStr(cStr, nLen - nI + 1, 1)) * (Mod(nI - 1, 8) + 2)
    Next nI

    nDV := 11 - Mod(nSoma, 11)
    If nDV <= 1 .Or. nDV >= 10
        nDV := 1
    EndIf

Return AllTrim(Str(nDV))

//=================================================================
// IMPRESSAO (mesmo layout do boleto do IMPRIMEBOL)
//=================================================================

/*/ Uma folha por boleto: "Recibo do Pagador" em cima, "Ficha de Compensacao"
    embaixo, linha de corte entre as duas e codigo de barras no fim /*/
Static Function _BolImpTit(oPrn, aBanco, aSacado, aTitulo, aFont)

    Local nX := 0

    oPrn:StartPage()

    _BolBloco(oPrn, 0020, "Recibo do Pagador", "Autenticacao Mecanica", aBanco, aSacado, aTitulo, aFont)

    For nX := 15 To 545 Step 8                       // linha de corte
        oPrn:Line(0372, nX, 0372, nX + 4)
    Next nX

    _BolBloco(oPrn, 0400, "", "Autenticacao Mecanica / Ficha de Compensacao", aBanco, aSacado, aTitulo, aFont)

    oPrn:FwMsBar("INT25", 57.5, 1.3, aTitulo[TIT_CODBAR], oPrn, .F.,, .T., 0.02, 0.8, .F., "Arial",, .F., 1, 1, .F.)

    oPrn:EndPage()

Return

/*/ Desenha uma via a partir da linha nY. Colunas: esquerda 15-410 | direita 410-550 /*/
Static Function _BolBloco(oPrn, nY, cTitVia, cAutent, aBanco, aSacado, aTitulo, aFont)

    Local oFLab  := aFont[FNT_ROTULO]
    Local oFVal  := aFont[FNT_VALOR]
    Local cBenef := AllTrim(SM0->M0_NOMECOM) + " - CNPJ: " + Transform(SM0->M0_CGC, "@R 99.999.999/9999-99")
    Local cEndBe := AllTrim(SM0->M0_ENDENT) + " - " + AllTrim(SM0->M0_CIDENT) + "/" + AllTrim(SM0->M0_ESTENT) + ;
                    " - CEP: " + Transform(SM0->M0_CEPENT, "@R 99999-999")
    Local cAgCta := aBanco[BCO_AGE] + " / " + aBanco[BCO_CTA] + "-" + aBanco[BCO_DVCTA]
    Local cNNum  := aBanco[BCO_CART] + "/" + aTitulo[TIT_NNUM] + "-" + aTitulo[TIT_DVNNUM]
    Local cValor := AllTrim(Transform(aTitulo[TIT_VALOR], "@E 999,999,999.99"))
    Local nDir   := 410          // inicio da coluna da direita
    Local nFim   := 550          // margem direita
    Local nT     := nY + 20      // topo da caixa
    Local nI     := 0

    //-- Cabecalho: logo | 341-7 | linha digitavel | titulo da via
    If !Empty(aBanco[BCO_LOGO])
        oPrn:SayBitMap(nY - 2, 0020, aBanco[BCO_LOGO], 85, 18)
    EndIf
    oPrn:Line(nY - 4, 0112, nT, 0112)
    oPrn:Line(nY - 4, 0170, nT, 0170)
    oPrn:Say(nY + 15, 0120, aBanco[BCO_COD] + "-7", aFont[FNT_BANCO])
    oPrn:Say(nY + 15, 0178, aTitulo[TIT_LINDIG], aFont[FNT_LINDIG])
    If !Empty(cTitVia)
        oPrn:Say(nY + 15, 0495, cTitVia, oFLab)
    EndIf

    //-- Caixa externa, coluna da direita e linhas das 5 primeiras faixas (20 pts cada)
    oPrn:Box(nT, 0015, nT + 250, nFim)
    oPrn:Line(nT, nDir, nT + 250, nDir)
    For nI := 1 To 5
        oPrn:Line(nT + (nI * 20), 0015, nT + (nI * 20), nFim)
    Next nI

    //-- Faixas 1 a 3
    _BolCel(oPrn, nT,      0015, "Local de Pagamento", "PREFERENCIALMENTE NO ITAU ATE O VENCIMENTO. APOS O VENCIMENTO, SOMENTE NO ITAU", oFLab, oFVal)
    _BolDir(oPrn, nT,      nDir, nFim, "Vencimento", _BolData(aTitulo[TIT_VENCTO]), oFLab, oFVal)
    _BolCel(oPrn, nT + 20, 0015, "Beneficiario", cBenef, oFLab, oFVal)
    _BolDir(oPrn, nT + 20, nDir, nFim, "Agencia/Codigo do Beneficiario", cAgCta, oFLab, oFVal)
    _BolCel(oPrn, nT + 40, 0015, "Endereco Beneficiario / Beneficiario Avalista", cEndBe, oFLab, oFVal)
    _BolDir(oPrn, nT + 40, nDir, nFim, "Nosso Numero", cNNum, oFLab, oFVal)

    //-- Faixas 4 e 5 (divididas em 5 colunas)
    oPrn:Line(nT + 60, 0120, nT + 100, 0120)
    oPrn:Line(nT + 60, 0200, nT + 100, 0200)
    oPrn:Line(nT + 60, 0255, nT + 100, 0255)
    oPrn:Line(nT + 60, 0300, nT + 100, 0300)
    _BolCel(oPrn, nT + 60, 0015, "Data do Documento",     _BolData(aTitulo[TIT_EMISSAO]), oFLab, oFVal)
    _BolCel(oPrn, nT + 60, 0120, "Numero do Documento",   aTitulo[TIT_NUM],               oFLab, oFVal)
    _BolCel(oPrn, nT + 60, 0200, "Especie Doc.",          "DM",                           oFLab, oFVal)
    _BolCel(oPrn, nT + 60, 0255, "Aceite",                "N",                            oFLab, oFVal)
    _BolCel(oPrn, nT + 60, 0300, "Data de Processamento", _BolData(dDataBase),            oFLab, oFVal)
    _BolDir(oPrn, nT + 60, nDir, nFim, "(=) Valor do Documento", cValor, oFLab, oFVal)
    _BolCel(oPrn, nT + 80, 0015, "Uso do Banco", "",               oFLab, oFVal)
    _BolCel(oPrn, nT + 80, 0120, "Carteira",     aBanco[BCO_CART], oFLab, oFVal)
    _BolCel(oPrn, nT + 80, 0200, "Especie",      "R$",             oFLab, oFVal)
    _BolCel(oPrn, nT + 80, 0255, "Quantidade",   "",               oFLab, oFVal)
    _BolCel(oPrn, nT + 80, 0300, "Valor",        "",               oFLab, oFVal)
    _BolDir(oPrn, nT + 80, nDir, nFim, "(-) Desconto/Abatimento", "", oFLab, oFVal)

    //-- Instrucoes (esquerda) e caixas de valores (direita)
    oPrn:Say(nT + 107, 0018, "Instrucoes (Todas as informacoes deste bloqueto sao de exclusiva responsabilidade do beneficiario)", oFLab)
    For nI := 1 To Len(aTitulo[TIT_MSGS])
        oPrn:Say(nT + 110 + (nI * 12), 0022, aTitulo[TIT_MSGS][nI], oFVal)
    Next nI

    oPrn:Line(nT + 120, nDir, nT + 120, nFim)
    oPrn:Line(nT + 140, nDir, nT + 140, nFim)
    oPrn:Line(nT + 160, nDir, nT + 160, nFim)
    oPrn:Line(nT + 180, 0015, nT + 180, nFim)
    _BolDir(oPrn, nT + 100, nDir, nFim, "(-) Outras Deducoes",   "", oFLab, oFVal)
    _BolDir(oPrn, nT + 120, nDir, nFim, "(+) Mora/Multa",        "", oFLab, oFVal)
    _BolDir(oPrn, nT + 140, nDir, nFim, "(+) Outros Acrescimos", "", oFLab, oFVal)
    _BolDir(oPrn, nT + 160, nDir, nFim, "(=) Valor Cobrado",     "", oFLab, oFVal)

    //-- Pagador | Codigo de baixa
    oPrn:Say(nT + 187, 0018, "Pagador", oFLab)
    oPrn:Say(nT + 198, 0022, aSacado[1], oFVal)
    oPrn:Say(nT + 209, 0022, aSacado[2], oFVal)
    oPrn:Say(nT + 220, 0022, aSacado[3], oFVal)
    oPrn:Say(nT + 245, 0018, "Pagador / Avalista:", oFLab)
    oPrn:Say(nT + 187, nDir + 3, "Codigo de Baixa", oFLab)

    oPrn:Say(nT + 260, 0400, cAutent, oFLab)

Return

/*/ Celula da esquerda: rotulo pequeno em cima, valor em negrito embaixo /*/
Static Function _BolCel(oPrn, nTop, nCol, cLabel, cValor, oFLab, oFVal)
    oPrn:Say(nTop + 7, nCol + 3, cLabel, oFLab)
    If !Empty(cValor)
        oPrn:Say(nTop + 17, nCol + 6, cValor, oFVal)
    EndIf
Return

/*/ Celula da coluna da direita: valor alinhado a direita /*/
Static Function _BolDir(oPrn, nTop, nIni, nFim, cLabel, cValor, oFLab, oFVal)
    oPrn:Say(nTop + 7, nIni + 3, cLabel, oFLab)
    If !Empty(cValor)
        oPrn:SayAlign(nTop + 9, nIni + 3, cValor, oFVal, nFim - nIni - 8, 10, , 1 /*direita*/)
    EndIf
Return

/*/ Data como dd/mm/aaaa, sem depender da configuracao de data da sessao /*/
Static Function _BolData(dData)
Return StrZero(Day(dData), 2) + "/" + StrZero(Month(dData), 2) + "/" + StrZero(Year(dData), 4)
