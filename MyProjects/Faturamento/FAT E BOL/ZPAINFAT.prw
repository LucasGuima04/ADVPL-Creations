#Include "Protheus.ch"
#Include "TopConn.ch"
#Include "FWMVCDef.ch"

/*/{Protheus.doc} ZPAINFAT
Painel de documentos por carga (OMS).

Fluxo:
  1) "Faturar carga": abre o Documento de Saida por Carga padrao (MATA460B)
  2) A NF-e e transmitida automaticamente
  3) Marcar as cargas liberadas e clicar em "Gerar documentos": escolhe a pasta,
     escolhe os boletos e gera. Sai na pasta escolhida:
       - DANFES_<data>_<hora>.pdf        um PDF com os DANFEs de todas as notas
       - <chave>-procNFe.xml             um XML por nota (buscado no TSS)
       - BOLETOS - NFs <notas>.pdf       um PDF com os boletos (FXBOL002)
       - relCargas1_<carga>_<hora>.pdf   conferencia + romaneio, um por carga
  4) "Gerar DANFE": DANFE (e XML, se pedido) de notas avulsas, sem carga
  5) "Visualizar carga": pedidos da carga posicionada, para conferencia
  6) "Monitor": situacao na Sefaz (TSS) das notas da carga posicionada
  7) "Imprimir boletos": abre o IMPRIMEBOL para reimpressao manual
  8) "Pesquisar pedido": abre a visualizacao do pedido (MATA410) e posiciona na carga dele

Como as partes conversam:
  - A geracao roda em outra sessao do servidor (StartJob -> U_ZPFJOB); a tela so
    espera e depois copia os arquivos para a maquina do usuario.
  - O MATA460B roda com a tela do painel FECHADA: o botao fecha a tela, o
    U_ZPAINFAT chama o MATA460B e reabre o painel na volta (ver U_ZPAINFAT).

Legenda:
  Branco   = carga montada, ainda sem nota
  Amarelo  = faturada, aguardando autorizacao da Sefaz
  Vermelho = alguma nota da carga rejeitada ou denegada
  Verde    = todas as notas autorizadas (liberada para gerar)

Parametro "Somente pendentes e faturadas hoje": as cargas totalmente autorizadas
so aparecem se foram faturadas hoje (data-base), mesmo fora do periodo; as
pendentes (sem nota, aguardando ou rejeitadas) aparecem se a data da carga
estiver no periodo.

Chamada pelo menu (modulo 39 - OMS): U_ZPAINFAT
@type User Function
@author Lucas Guimarães
@data 13/11/2026
/*/

Static oTmpTab  := Nil
Static cAlsTmp  := ""
Static oMark    := Nil
Static dParDe   := CToD("")
Static dParAte  := CToD("")
Static lParHoje := .T.         // "Somente pendentes e faturadas hoje"
Static cAcao    := ""          // acao pedida pela tela para rodar com o painel fechado

// Boleto automatico (FXBOL002 / U_FXBOL002A)
#Define ZP_BOL_BANCO   "341"
#Define ZP_BOL_AGENCIA "7372"
#Define ZP_BOL_CONTA   "19751"
#Define ZP_BOL_SUBCTA  "003"
#Define ZP_BOL_CART    "109"
#Define ZP_BOL_MULTA   2          // % de multa impresso nas instrucoes
#Define ZP_BOL_JUROS   1          // % de juros ao mes (impresso como valor ao dia = % / 30)
#Define ZP_BOL_LOGO    "\boletos_totvsip\logotipos\logo_itau.bmp"

// Serie sugerida na tela "Gerar DANFE"
#Define ZP_SERIE_PAD   "001"

User Function ZPAINFAT()

    Local cFunAnt := ""

    If !ZPerg()
        Return
    EndIf

    // A tela e montada dentro de um laco. Quando o usuario pede "Faturar carga",
    // a tela e a tabela temporaria sao destruidas, o MATA460B roda sozinho (como
    // se fosse aberto pelo menu) e o painel e montado de novo, ja atualizado.
    While .T.

        cAcao := ""

        ZCriaTmp()
        Processa({|| ZCarrega()}, "Aguarde", "Buscando cargas...")
        ZBrowse()                      // so retorna quando a tela e fechada

        oMark := Nil
        If oTmpTab <> Nil
            oTmpTab:Delete()
            oTmpTab := Nil
        EndIf

        If cAcao <> "FAT"
            Exit
        EndIf

        // O MATA460B roda com o nome de rotina dele (como se viesse do menu),
        // para gravar e reler os proprios parametros (faixa de cargas etc.)
        cFunAnt := FunName()
        SetFunName("MATA460B")
        ZLimpaAmb()
        MATA460B()
        ZLimpaAmb()
        SetFunName(cFunAnt)
    EndDo

Return

//------------------------------------------------------------------
// {Campo, Titulo, Tipo, Tam, Dec, Picture, Visivel}
Static Function ZCampos()

    Local aCpos := {}

    aAdd(aCpos, {"TR_OK"    , "Marca"          , "C", 2                       , 0, ""              , .F.})
    aAdd(aCpos, {"TR_CARGA" , "Carga"          , "C", TamSX3("DAK_COD")[1]    , 0, "@!"            , .T.})
    aAdd(aCpos, {"TR_SEQCAR", "Seq."           , "C", TamSX3("DAK_SEQCAR")[1] , 0, "@!"            , .T.})
    aAdd(aCpos, {"TR_DATA"  , "Data Carga"     , "D", 8                       , 0, ""              , .T.})
    aAdd(aCpos, {"TR_TRANSP", "Transportadora" , "C", TamSX3("A4_NREDUZ")[1]  , 0, "@!"            , .T.})
    aAdd(aCpos, {"TR_QTDNF" , "Qtd Notas"      , "N", 5                       , 0, "@E 99999"      , .T.})
    aAdd(aCpos, {"TR_QTDAUT", "Autorizadas"    , "N", 5                       , 0, "@E 99999"      , .T.})
    aAdd(aCpos, {"TR_PESO"  , "Peso Bruto"     , "N", 14                      , 3, "@E 999,999,999.999", .T.})
    aAdd(aCpos, {"TR_VALOR" , "Valor"          , "N", 16                      , 2, "@E 9,999,999,999.99", .T.})
    aAdd(aCpos, {"TR_STATUS", "Status"         , "C", 1                       , 0, ""              , .F.})

Return aCpos

//------------------------------------------------------------------
Static Function ZPerg()

    Local aPergs := {}
    Local aRet   := {}

    aAdd(aPergs, {1, "Data da carga de" , IIf(Empty(dParDe) , Date() - 7, dParDe) , "", "", "", "", 60, .T.})
    aAdd(aPergs, {1, "Data da carga ate", IIf(Empty(dParAte), Date()    , dParAte), "", "", "", "", 60, .T.})
    aAdd(aPergs, {4, "Filtro", lParHoje, "Somente pendentes e faturadas hoje", 120, "", .F.})

    If !ParamBox(aPergs, "Painel de Documentos por Carga", @aRet)
        Return .F.
    EndIf

    dParDe   := aRet[1]
    dParAte  := aRet[2]
    lParHoje := aRet[3]

Return .T.

//------------------------------------------------------------------
Static Function ZCriaTmp()

    Local aCpos   := ZCampos()
    Local aFields := {}
    Local nI

    For nI := 1 To Len(aCpos)
        aAdd(aFields, {aCpos[nI,1], aCpos[nI,3], aCpos[nI,4], aCpos[nI,5]})
    Next nI

    oTmpTab := FWTemporaryTable():New(GetNextAlias())
    oTmpTab:SetFields(aFields)
    oTmpTab:AddIndex("01", {"TR_CARGA", "TR_SEQCAR"})
    oTmpTab:Create()

    cAlsTmp := oTmpTab:GetAlias()

Return

//------------------------------------------------------------------
// Abre uma consulta e devolve o alias (quem chama fecha com DbCloseArea)
Static Function ZAbreQry(cQry)

    Local cAlias := GetNextAlias()

    DbUseArea(.T., "TOPCONN", TCGenQry(,, ChangeQuery(cQry)), cAlias, .F., .T.)

Return cAlias

//------------------------------------------------------------------
// Carrega as cargas com a contagem de notas autorizadas e rejeitadas
Static Function ZCarrega()

    Local cAlias  := ""
    Local cQry    := ""
    Local cSF2    := RetSqlName("SF2")
    Local cFilF2  := xFilial("SF2")
    Local cHoje   := DToS(dDataBase)
    Local cNFCar  := ""
    Local cStatus := ""

    TCSqlExec("DELETE FROM " + oTmpTab:GetRealName())
    TCRefresh(oTmpTab:GetRealName())

    // Notas da carga (usado nas subconsultas)
    cNFCar := " FROM " + cSF2 + " F2 WHERE F2.F2_FILIAL = '" + cFilF2 + "' AND F2.F2_CARGA = DAK.DAK_COD " + ;
              " AND F2.F2_SEQCAR = DAK.DAK_SEQCAR AND F2.D_E_L_E_T_ = ' ' "

    cQry += " SELECT DAK.DAK_COD, DAK.DAK_SEQCAR, DAK.DAK_DATA, DAK.DAK_PESO, DAK.DAK_VALOR, "
    cQry += "        COALESCE(SA4.A4_NREDUZ, ' ') AS TRANSP, "
    cQry += "        (SELECT COUNT(*) " + cNFCar + ") AS QTDNF, "
    cQry += "        (SELECT COUNT(*) " + cNFCar + " AND F2.F2_FIMP = 'S') AS QTDAUT, "
    cQry += "        (SELECT COUNT(*) " + cNFCar + " AND F2.F2_FIMP IN ('N','D')) AS QTDREJ, "
    cQry += "        (SELECT COALESCE(MAX(F2.F2_EMISSAO), ' ') " + cNFCar + ") AS ULTEMI "
    cQry += "   FROM " + RetSqlName("DAK") + " DAK "
    cQry += "   LEFT JOIN " + RetSqlName("SA4") + " SA4 "
    cQry += "          ON SA4.A4_FILIAL = '" + xFilial("SA4") + "' AND SA4.A4_COD = DAK.DAK_TRANSP "
    cQry += "         AND SA4.D_E_L_E_T_ = ' ' "
    cQry += "  WHERE DAK.DAK_FILIAL = '" + xFilial("DAK") + "' "
    cQry += "    AND DAK.D_E_L_E_T_ = ' ' "
    If lParHoje
        // periodo informado OU faturada hoje (mesmo que a carga seja de outro dia)
        cQry += "    AND ( DAK.DAK_DATA BETWEEN '" + DToS(dParDe) + "' AND '" + DToS(dParAte) + "' "
        cQry += "          OR EXISTS (SELECT 1 " + cNFCar + " AND F2.F2_EMISSAO = '" + cHoje + "') ) "
    Else
        cQry += "    AND DAK.DAK_DATA BETWEEN '" + DToS(dParDe) + "' AND '" + DToS(dParAte) + "' "
    EndIf
    cQry += "  ORDER BY DAK.DAK_COD DESC, DAK.DAK_SEQCAR "

    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())

        // sem nota / rejeitada ou denegada / aguardando autorizacao / liberada
        Do Case
            Case (cAlias)->QTDNF == 0
                cStatus := "S"
            Case (cAlias)->QTDREJ > 0
                cStatus := "R"
            Case (cAlias)->QTDAUT < (cAlias)->QTDNF
                cStatus := "A"
            OtherWise
                cStatus := "L"
        EndCase

        // Filtro "hoje": carga toda autorizada so aparece se foi faturada hoje
        If lParHoje .And. cStatus == "L" .And. AllTrim((cAlias)->ULTEMI) <> cHoje
            (cAlias)->(DbSkip())
            Loop
        EndIf

        RecLock(cAlsTmp, .T.)
            (cAlsTmp)->TR_OK     := "  "
            (cAlsTmp)->TR_CARGA  := (cAlias)->DAK_COD
            (cAlsTmp)->TR_SEQCAR := (cAlias)->DAK_SEQCAR
            (cAlsTmp)->TR_DATA   := SToD((cAlias)->DAK_DATA)
            (cAlsTmp)->TR_TRANSP := (cAlias)->TRANSP
            (cAlsTmp)->TR_QTDNF  := (cAlias)->QTDNF
            (cAlsTmp)->TR_QTDAUT := (cAlias)->QTDAUT
            (cAlsTmp)->TR_PESO   := (cAlias)->DAK_PESO
            (cAlsTmp)->TR_VALOR  := (cAlias)->DAK_VALOR
            (cAlsTmp)->TR_STATUS := cStatus
        (cAlsTmp)->(MsUnlock())
        (cAlias)->(DbSkip())
    EndDo
    (cAlias)->(DbCloseArea())

    (cAlsTmp)->(DbGoTop())

Return

//------------------------------------------------------------------
Static Function ZBrowse()

    Local aCpos    := ZCampos()
    Local aColumns := {}
    Local oCol     := Nil
    Local nI

    For nI := 1 To Len(aCpos)
        If aCpos[nI,7]
            oCol := FWBrwColumn():New()
            oCol:SetData(&("{|| " + aCpos[nI,1] + " }"))
            oCol:SetTitle(aCpos[nI,2])
            oCol:SetType(aCpos[nI,3])
            oCol:SetSize(aCpos[nI,4])
            oCol:SetDecimal(aCpos[nI,5])
            oCol:SetPicture(aCpos[nI,6])
            aAdd(aColumns, oCol)
        EndIf
    Next nI

    oMark := FWMarkBrowse():New()
    oMark:SetAlias(cAlsTmp)
    oMark:SetTemporary(.T.)
    oMark:SetFieldMark("TR_OK")
    oMark:SetColumns(aColumns)
    oMark:SetDescription("Painel de Documentos por Carga")
    oMark:SetMenuDef("ZPAINFAT")
    oMark:DisableDetails()

    oMark:AddLegend("TR_STATUS == 'S'", "WHITE" , "Carga sem nota (faturar)")
    oMark:AddLegend("TR_STATUS == 'A'", "YELLOW", "Aguardando autorizacao Sefaz")
    oMark:AddLegend("TR_STATUS == 'R'", "RED"   , "Nota rejeitada ou denegada na carga")
    oMark:AddLegend("TR_STATUS == 'L'", "GREEN" , "Todas as notas autorizadas")

    oMark:Activate()

Return

//------------------------------------------------------------------
Static Function MenuDef()

    Local aRotina := {}

    ADD OPTION aRotina TITLE "Gerar documentos" ACTION "U_ZPFGER" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Gerar DANFE"      ACTION "U_ZPFDAN" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Visualizar carga" ACTION "U_ZPFVIS" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Monitor"          ACTION "U_ZPFMON" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Atualizar"        ACTION "U_ZPFATU" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Faturar carga"    ACTION "U_ZPFFAT" OPERATION 3 ACCESS 0
    ADD OPTION aRotina TITLE "Imprimir boletos" ACTION "U_ZPFBOL" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Pesquisar pedido" ACTION "U_ZPFPED" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Parametros"       ACTION "U_ZPFPAR" OPERATION 3 ACCESS 0

Return aRotina

//------------------------------------------------------------------
User Function ZPFATU()
    Processa({|| ZCarrega()}, "Aguarde", "Atualizando cargas...")
    oMark:Refresh(.T.)
Return

User Function ZPFPAR()
    If ZPerg()
        U_ZPFATU()
    EndIf
Return

// "Faturar carga": nao chama o MATA460B daqui de dentro. So registra o pedido e
// fecha a tela; o laco do U_ZPAINFAT chama o MATA460B e reabre o painel.
User Function ZPFFAT()

    cAcao := "FAT"

    If FindFunction("CloseBrowse")
        CloseBrowse()
    Else
        MsgInfo("Feche o painel: o faturamento abre em seguida e o painel volta depois.", "Faturar carga")
    EndIf

Return

// "Imprimir boletos": abre o IMPRIMEBOL (reimpressao manual)
User Function ZPFBOL()

    If ExistBlock("IMPRIMEBOL")
        ExecBlock("IMPRIMEBOL", .F., .F.)          // U_IMPRIMEBOL
    ElseIf FindFunction("IMPRIMEBOL")
        &("IMPRIMEBOL()")                           // funcao sem U_
    Else
        MsgStop("Rotina IMPRIMEBOL nao encontrada no RPO.", "Atencao")
    EndIf

Return

//------------------------------------------------------------------
// Precaucao antes/depois do MATA460B: tabelas do faturamento sem filtro,
// na ordem 1 e sem travas de registro pendentes nesta sessao.
Static Function ZLimpaAmb()

    Local aTabs := {"SC5","SC6","SC9","SD2","SF2","SE1","DAK","DAI"}
    Local nI

    For nI := 1 To Len(aTabs)
        If Select(aTabs[nI]) > 0
            (aTabs[nI])->(DbClearFilter())
            (aTabs[nI])->(DbSetOrder(1))
        EndIf
    Next nI

    MsUnlockAll()

Return

//==================================================================
// GERAR DOCUMENTOS (cargas marcadas)
//==================================================================

// Botao "Gerar documentos"
// Ordem: cargas marcadas -> pasta de destino -> escolha dos boletos -> geracao
User Function ZPFGER()

    Local aCargas  := {}           // {carga, sequencia}
    Local cParam   := ""
    Local cLocal   := ""
    Local lHtml    := ZEhHtml()
    Local aTit     := {}           // titulos para a escolha dos boletos
    Local cBolRecs := ""           // RECNOs da SE1 escolhidos, separados por virgula
    Local cExec    := ""
    Local aLog     := {}
    Local nI

    // Linha marcada = TR_OK preenchido (a temporaria e so desta tela)
    (cAlsTmp)->(DbGoTop())
    While !(cAlsTmp)->(Eof())
        If !Empty((cAlsTmp)->TR_OK)
            aAdd(aCargas, {(cAlsTmp)->TR_CARGA, (cAlsTmp)->TR_SEQCAR})
            // carga + sequencia com tamanho fixo (sequencia vazia preservada)
            cParam += IIf(Empty(cParam), "", "|") + (cAlsTmp)->TR_CARGA + (cAlsTmp)->TR_SEQCAR
        EndIf
        (cAlsTmp)->(DbSkip())
    EndDo
    (cAlsTmp)->(DbGoTop())

    If Empty(aCargas)
        MsgInfo("Marque ao menos uma carga.", "Atencao")
        Return
    EndIf

    // 1) Pasta de destino
    If !ZPasta(lHtml, @cLocal)
        Return
    EndIf

    // 2) Escolha dos boletos (titulos das notas das cargas marcadas)
    aTit := ZTitCargas(aCargas)
    If !Empty(aTit)
        If !ZSelBoletos(@aTit)
            MsgInfo("Geracao cancelada. Nada foi gerado.", "Atencao")
            Return
        EndIf
        For nI := 1 To Len(aTit)
            If aTit[nI,1]
                cBolRecs += IIf(Empty(cBolRecs), "", ",") + cValToChar(aTit[nI,12])
            EndIf
        Next nI
    EndIf

    // 3) Geracao em outra sessao do servidor
    cExec := ZDirExec()
    aLog  := ZRodaJob("CARGA", cParam, cExec, cBolRecs, .T., ;
                      "Gerando documentos de " + cValToChar(Len(aCargas)) + " carga(s)...")

    // 4) Desmarca as cargas (a cor continua a da situacao das notas)
    (cAlsTmp)->(DbGoTop())
    While !(cAlsTmp)->(Eof())
        If !Empty((cAlsTmp)->TR_OK)
            RecLock(cAlsTmp, .F.)
                (cAlsTmp)->TR_OK := "  "
            (cAlsTmp)->(MsUnlock())
        EndIf
        (cAlsTmp)->(DbSkip())
    EndDo
    (cAlsTmp)->(DbGoTop())

    // 5) Copia para a maquina do usuario e limpa o servidor
    ZFinaliza(cExec, lHtml, cLocal, @aLog)

    oMark:Refresh(.T.)
    ZShowLog(aLog)

Return

//------------------------------------------------------------------
// Titulos (tipo NF, com saldo) das notas das cargas marcadas, para a escolha
// dos boletos. So entram cargas com todas as notas autorizadas, a mesma
// regra da geracao.
// Linha: {lMarcado, prefixo, numero, parcela, tipo, emissao, vencimento,
//         cliente, loja, nome, saldo, recno SE1, ja tem boleto?}
Static Function ZTitCargas(aCargas)

    Local aTit   := {}
    Local cAlias := ""
    Local cQry   := ""
    Local cSF2   := RetSqlName("SF2")
    Local nI

    For nI := 1 To Len(aCargas)

        cQry := " SELECT E1.R_E_C_N_O_ AS REC, E1.E1_PREFIXO, E1.E1_NUM, E1.E1_PARCELA, E1.E1_TIPO, "
        cQry += "        E1.E1_EMISSAO, E1.E1_VENCTO, E1.E1_CLIENTE, E1.E1_LOJA, E1.E1_NOMCLI, "
        cQry += "        E1.E1_SALDO, E1.E1_NUMBCO "
        cQry += "   FROM " + cSF2 + " F2 "
        cQry += "  INNER JOIN " + RetSqlName("SE1") + " E1 "
        cQry += "     ON E1.E1_FILIAL  = '" + xFilial("SE1") + "' "
        cQry += "    AND E1.E1_PREFIXO = F2.F2_PREFIXO "
        cQry += "    AND E1.E1_NUM     = F2.F2_DUPL "
        cQry += "    AND E1.E1_CLIENTE = F2.F2_CLIENTE "
        cQry += "    AND E1.E1_LOJA    = F2.F2_LOJA "
        cQry += "    AND E1.E1_TIPO    = 'NF' "
        cQry += "    AND E1.E1_SALDO   > 0 "
        cQry += "    AND E1.D_E_L_E_T_ = ' ' "
        cQry += "  WHERE F2.F2_FILIAL  = '" + xFilial("SF2") + "' "
        cQry += "    AND F2.F2_CARGA   = '" + aCargas[nI,1] + "' "
        cQry += "    AND F2.F2_SEQCAR  = '" + aCargas[nI,2] + "' "
        cQry += "    AND F2.F2_DUPL   <> ' ' "
        cQry += "    AND F2.D_E_L_E_T_ = ' ' "
        cQry += "    AND NOT EXISTS (SELECT 1 FROM " + cSF2 + " X "
        cQry += "                     WHERE X.F2_FILIAL = F2.F2_FILIAL AND X.F2_CARGA = F2.F2_CARGA "
        cQry += "                       AND X.F2_SEQCAR = F2.F2_SEQCAR AND X.F2_FIMP <> 'S' "
        cQry += "                       AND X.D_E_L_E_T_ = ' ') "
        cQry += "  ORDER BY E1.E1_NUM, E1.E1_PARCELA "
        cAlias := ZAbreQry(cQry)

        While !(cAlias)->(Eof())
            aAdd(aTit, { .T., (cAlias)->E1_PREFIXO, (cAlias)->E1_NUM, (cAlias)->E1_PARCELA, (cAlias)->E1_TIPO, ;
                         SToD((cAlias)->E1_EMISSAO), SToD((cAlias)->E1_VENCTO), (cAlias)->E1_CLIENTE, (cAlias)->E1_LOJA, ;
                         AllTrim((cAlias)->E1_NOMCLI), (cAlias)->E1_SALDO, (cAlias)->REC, !Empty((cAlias)->E1_NUMBCO) })
            (cAlias)->(DbSkip())
        EndDo
        (cAlias)->(DbCloseArea())
    Next nI

Return aTit

//------------------------------------------------------------------
// Tela de escolha dos boletos: caixinha por titulo (duplo clique marca e
// desmarca) e botao "Marca todos". Todos vem marcados.
// Retorna .F. se o usuario cancelar. Confirmar sem nenhum marcado = gerar
// os demais documentos sem boleto.
Static Function ZSelBoletos(aTit)

    Local oDlg  := Nil
    Local oLbx  := Nil
    Local oSay  := Nil
    Local oOk   := LoadBitmap(GetResources(), "LBOK")
    Local oNo   := LoadBitmap(GetResources(), "LBNO")
    Local lConf := .F.
    Local cTot  := ZSelTot(aTit)

    DEFINE MSDIALOG oDlg TITLE "Boletos a gerar" FROM 0, 0 TO 440, 960 PIXEL

    @ 005, 005 LISTBOX oLbx FIELDS HEADER " ", "Prefixo", "Numero", "Parc.", "Tipo", "Emissao", "Vencimento", ;
               "Cliente", "Loja", "Nome", "Saldo", "Ja tem boleto" ;
               SIZE 472, 180 OF oDlg PIXEL ;
               ON DBLCLICK (aTit[oLbx:nAt,1] := !aTit[oLbx:nAt,1], oLbx:Refresh(), oSay:SetText(ZSelTot(aTit)))

    oLbx:SetArray(aTit)
    oLbx:bLine := {|| { IIf(aTit[oLbx:nAt,1], oOk, oNo), ;
                        aTit[oLbx:nAt,2], aTit[oLbx:nAt,3], aTit[oLbx:nAt,4], aTit[oLbx:nAt,5], ;
                        DToC(aTit[oLbx:nAt,6]), DToC(aTit[oLbx:nAt,7]), aTit[oLbx:nAt,8], aTit[oLbx:nAt,9], ;
                        aTit[oLbx:nAt,10], Transform(aTit[oLbx:nAt,11], "@E 999,999,999.99"), ;
                        IIf(aTit[oLbx:nAt,13], "Sim", "Nao") } }

    @ 195, 005 BUTTON "Marca todos" SIZE 50, 13 OF oDlg PIXEL ;
               ACTION (ZSelTodos(@aTit), oLbx:Refresh(), oSay:SetText(ZSelTot(aTit)))
    @ 198, 065 SAY oSay VAR cTot SIZE 260, 10 OF oDlg PIXEL
    @ 195, 365 BUTTON "Confirmar" SIZE 50, 13 OF oDlg PIXEL ACTION (lConf := .T., oDlg:End())
    @ 195, 425 BUTTON "Cancelar"  SIZE 50, 13 OF oDlg PIXEL ACTION oDlg:End()

    ACTIVATE MSDIALOG oDlg CENTERED

Return lConf

// "Marca todos": se todos ja estao marcados, desmarca todos; senao marca todos
Static Function ZSelTodos(aTit)

    Local lMarca := aScan(aTit, {|x| !x[1]}) > 0

    aEval(aTit, {|x| x[1] := lMarca})

Return

// Texto do rodape: quantidade e saldo dos titulos marcados
Static Function ZSelTot(aTit)

    Local nQtd := 0
    Local nVal := 0

    aEval(aTit, {|x| IIf(x[1], (nQtd++, nVal += x[11]), Nil)})

Return "Titulo(s) selecionado(s): " + cValToChar(nQtd) + "      Saldo total: " + AllTrim(Transform(nVal, "@E 999,999,999.99"))

//==================================================================
// GERAR DANFE (notas avulsas)
//==================================================================

// Botao "Gerar DANFE": pasta -> parametros (saida fixa, nota de/ate, serie,
// exportar XML) -> geracao de um PDF com os DANFEs das notas autorizadas
User Function ZPFDAN()

    Local lHtml   := ZEhHtml()
    Local cLocal  := ""
    Local aPergs  := {}
    Local aRet    := {}
    Local nTamDoc := TamSX3("F2_DOC")[1]
    Local nTamSer := TamSX3("F2_SERIE")[1]
    Local cNfDe   := ""
    Local cNfAte  := ""
    Local cSerie  := ""
    Local lXml    := .F.
    Local cAlias  := ""
    Local cQry    := ""
    Local cParam  := ""
    Local cNaoAut := ""
    Local nQtd    := 0
    Local cExec   := ""
    Local aLog    := {}

    // 1) Pasta de destino
    If !ZPasta(lHtml, @cLocal)
        Return
    EndIf

    // 2) Parametros
    aAdd(aPergs, {1, "Operacao" , "2-Saida"                  , "@!", "", "", ".F.", 50, .F.})
    aAdd(aPergs, {1, "Nota de"  , Space(nTamDoc)              , "@!", "", "", ""   , 60, .T.})
    aAdd(aPergs, {1, "Nota ate" , Space(nTamDoc)              , "@!", "", "", ""   , 60, .F.})
    aAdd(aPergs, {1, "Serie"    , PadR(ZP_SERIE_PAD, nTamSer) , "@!", "", "", ""   , 30, .T.})
    aAdd(aPergs, {4, "XML"      , .T., "Exportar XML junto", 90, "", .F.})

    If !ParamBox(aPergs, "Gerar DANFE", @aRet)
        Return
    EndIf

    // Numero com zeros a esquerda (81959 -> 000081959); "ate" vazio = so a nota "de"
    cNfDe  := PadL(AllTrim(aRet[2]), nTamDoc, "0")
    cNfAte := IIf(Empty(aRet[3]), cNfDe, PadL(AllTrim(aRet[3]), nTamDoc, "0"))
    cSerie := PadR(AllTrim(aRet[4]), nTamSer)
    lXml   := aRet[5]

    If cNfAte < cNfDe
        MsgInfo("A nota final e menor que a nota inicial.", "Gerar DANFE")
        Return
    EndIf

    // 3) Notas de saida da faixa; so as autorizadas vao para o DANFE
    cQry := " SELECT F2_DOC, F2_SERIE, F2_FIMP, F2_CHVNFE "
    cQry += "   FROM " + RetSqlName("SF2")
    cQry += "  WHERE F2_FILIAL = '" + xFilial("SF2") + "' "
    cQry += "    AND F2_DOC BETWEEN '" + cNfDe + "' AND '" + cNfAte + "' "
    cQry += "    AND F2_SERIE = '" + cSerie + "' "
    cQry += "    AND D_E_L_E_T_ = ' ' "
    cQry += "  ORDER BY F2_DOC "
    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())
        If (cAlias)->F2_FIMP == "S"
            // doc + serie + chave (doc e serie com tamanho fixo)
            cParam += IIf(Empty(cParam), "", "|") + (cAlias)->F2_DOC + (cAlias)->F2_SERIE + AllTrim((cAlias)->F2_CHVNFE)
            nQtd++
        Else
            cNaoAut += AllTrim((cAlias)->F2_DOC) + " (" + ZDescFimp((cAlias)->F2_FIMP) + ")" + CRLF
        EndIf
        (cAlias)->(DbSkip())
    EndDo
    (cAlias)->(DbCloseArea())

    If !Empty(cNaoAut)
        aAdd(aLog, "Notas nao autorizadas, sem DANFE:" + CRLF + cNaoAut)
    EndIf

    If nQtd == 0
        aAdd(aLog, "Nenhuma nota autorizada encontrada para a serie " + AllTrim(cSerie) + ;
                   " entre " + AllTrim(cNfDe) + " e " + AllTrim(cNfAte) + ".")
        ZShowLog(aLog)
        Return
    EndIf

    // 4) Geracao em outra sessao do servidor
    cExec := ZDirExec()
    aEval(ZRodaJob("DANFE", cParam, cExec, "", lXml, "Gerando DANFE de " + cValToChar(nQtd) + " nota(s)..."), ;
          {|x| aAdd(aLog, x)})

    // 5) Copia para a maquina do usuario e limpa o servidor
    ZFinaliza(cExec, lHtml, cLocal, @aLog)
    ZShowLog(aLog)

Return

//==================================================================
// VISUALIZAR CARGA
//==================================================================

// Botao "Visualizar carga": pedidos da carga posicionada no painel
User Function ZPFVIS()

    Local cCarga := (cAlsTmp)->TR_CARGA
    Local cSeq   := (cAlsTmp)->TR_SEQCAR
    Local aPed   := {}
    Local oDlg   := Nil
    Local oLbx   := Nil
    Local cCab   := ""
    Local cTot   := ""
    Local nPeso  := 0
    Local nValor := 0
    Local nNfs   := 0
    Local nAut   := 0
    Local nI

    If Empty(cCarga)
        MsgInfo("Posicione em uma carga (clique na linha) e tente de novo.", "Visualizar carga")
        Return
    EndIf

    FWMsgRun(, {|| aPed := ZPedCarga(cCarga, cSeq) }, "Aguarde", "Buscando pedidos da carga...")

    If Empty(aPed)
        MsgInfo("Nenhum pedido encontrado na carga " + AllTrim(cCarga) + ".", "Visualizar carga")
        Return
    EndIf

    For nI := 1 To Len(aPed)
        nPeso  += aPed[nI,11]
        nValor += aPed[nI,12]
        If !Empty(aPed[nI,13])
            nNfs++
            If aPed[nI,15] == "S"
                nAut++
            EndIf
        EndIf
    Next nI

    cCab := "Carga " + AllTrim(cCarga) + IIf(Empty(cSeq), "", " / seq. " + AllTrim(cSeq)) + ;
            "   -   " + DToC((cAlsTmp)->TR_DATA) + "   -   " + AllTrim((cAlsTmp)->TR_TRANSP)
    cTot := cValToChar(Len(aPed)) + " pedido(s)   |   Peso: " + AllTrim(Transform(nPeso, "@E 999,999,999.999")) + ;
            "   |   Valor: " + AllTrim(Transform(nValor, "@E 999,999,999.99")) + ;
            "   |   Notas: " + cValToChar(nNfs) + " (" + cValToChar(nAut) + " autorizada(s))"

    DEFINE MSDIALOG oDlg TITLE "Visualizar carga" FROM 0, 0 TO 500, 1150 PIXEL

    @ 005, 005 SAY cCab SIZE 560, 10 OF oDlg PIXEL

    @ 018, 005 LISTBOX oLbx FIELDS HEADER "Seq.", "Pedido", "Cliente", "Loja", "Nome", "Cidade/UF", "Vendedor", ;
               "Cond. pagto", "Frete", "Quantidade", "Peso", "Valor", "Nota", "Situacao da nota" ;
               SIZE 565, 192 OF oDlg PIXEL ;
               ON DBLCLICK ZVisPed(aPed[oLbx:nAt,2])

    oLbx:SetArray(aPed)
    oLbx:bLine := {|| { aPed[oLbx:nAt,1], aPed[oLbx:nAt,2], aPed[oLbx:nAt,3], aPed[oLbx:nAt,4], aPed[oLbx:nAt,5], ;
                        aPed[oLbx:nAt,6], aPed[oLbx:nAt,7], aPed[oLbx:nAt,8], aPed[oLbx:nAt,9], ;
                        Transform(aPed[oLbx:nAt,10], "@E 999,999,999.99"), ;
                        Transform(aPed[oLbx:nAt,11], "@E 999,999.999"), ;
                        Transform(aPed[oLbx:nAt,12], "@E 999,999,999.99"), ;
                        aPed[oLbx:nAt,13], aPed[oLbx:nAt,14] } }

    @ 215, 005 SAY cTot SIZE 450, 10 OF oDlg PIXEL
    @ 230, 005 SAY "Duplo clique no pedido abre a visualizacao dele." SIZE 300, 10 OF oDlg PIXEL
    @ 228, 460 BUTTON "Ver pedido" SIZE 50, 13 OF oDlg PIXEL ACTION ZVisPed(aPed[oLbx:nAt,2])
    @ 228, 520 BUTTON "Fechar"     SIZE 50, 13 OF oDlg PIXEL ACTION oDlg:End()

    ACTIVATE MSDIALOG oDlg CENTERED

Return

//------------------------------------------------------------------
// Pedidos da carga com os dados de conferencia.
// Linha: {seq, pedido, cliente, loja, nome, cidade/UF, vendedor, cond. pagto,
//         frete, quantidade, peso, valor, nota/serie, situacao, F2_FIMP}
// Quantidade, valor e peso vem da liberacao (SC9) do pedido nesta carga;
// o peso e quantidade x peso bruto do produto (B1_PESBRU).
Static Function ZPedCarga(cCarga, cSeq)

    Local aPed   := {}
    Local cAlias := ""
    Local cQry   := ""
    Local cFrete := ""

    cQry := " SELECT X.*, COALESCE(F2.F2_FIMP, ' ') AS FIMP FROM ( "
    cQry += " SELECT DAI.DAI_SEQUEN AS SEQ, DAI.DAI_PEDIDO AS PEDIDO, DAI.DAI_CLIENT AS CLIENTE, DAI.DAI_LOJA AS LOJA, "
    cQry += "        COALESCE(A1.A1_NREDUZ, ' ') AS NREDUZ, COALESCE(A1.A1_MUN, ' ') AS MUN, COALESCE(A1.A1_EST, ' ') AS EST, "
    cQry += "        COALESCE(C5.C5_VEND1, ' ') AS VEND, COALESCE(A3.A3_NREDUZ, ' ') AS NOMVEN, "
    cQry += "        COALESCE(C5.C5_CONDPAG, ' ') AS CONDPAG, COALESCE(E4.E4_DESCRI, ' ') AS DESCPAG, "
    cQry += "        COALESCE(C5.C5_TPFRETE, ' ') AS TPFRETE, "
    cQry += "        COALESCE(C9.QTD, 0) AS QTD, COALESCE(C9.VALOR, 0) AS VALOR, COALESCE(C9.PESO, 0) AS PESO, "
    cQry += "        COALESCE(C9.NOTA, ' ') AS NOTA, COALESCE(C9.SERIE, ' ') AS SERIE "
    cQry += "   FROM " + RetSqlName("DAI") + " DAI "
    cQry += "   LEFT JOIN " + RetSqlName("SC5") + " C5 "
    cQry += "          ON C5.C5_FILIAL = '" + xFilial("SC5") + "' AND C5.C5_NUM = DAI.DAI_PEDIDO AND C5.D_E_L_E_T_ = ' ' "
    cQry += "   LEFT JOIN " + RetSqlName("SA1") + " A1 "
    cQry += "          ON A1.A1_FILIAL = '" + xFilial("SA1") + "' AND A1.A1_COD = DAI.DAI_CLIENT "
    cQry += "         AND A1.A1_LOJA = DAI.DAI_LOJA AND A1.D_E_L_E_T_ = ' ' "
    cQry += "   LEFT JOIN " + RetSqlName("SA3") + " A3 "
    cQry += "          ON A3.A3_FILIAL = '" + xFilial("SA3") + "' AND A3.A3_COD = C5.C5_VEND1 AND A3.D_E_L_E_T_ = ' ' "
    cQry += "   LEFT JOIN " + RetSqlName("SE4") + " E4 "
    cQry += "          ON E4.E4_FILIAL = '" + xFilial("SE4") + "' AND E4.E4_CODIGO = C5.C5_CONDPAG AND E4.D_E_L_E_T_ = ' ' "
    cQry += "   LEFT JOIN (SELECT C9_PEDIDO, SUM(C9_QTDLIB) AS QTD, SUM(C9_QTDLIB * C9_PRCVEN) AS VALOR, "
    cQry += "                     SUM(C9_QTDLIB * COALESCE(B1_PESBRU, 0)) AS PESO, "
    cQry += "                     MAX(C9_NFISCAL) AS NOTA, MAX(C9_SERIENF) AS SERIE "
    cQry += "                FROM " + RetSqlName("SC9") + " SC9 "
    cQry += "                LEFT JOIN " + RetSqlName("SB1") + " B1 "
    cQry += "                       ON B1.B1_FILIAL = '" + xFilial("SB1") + "' AND B1.B1_COD = SC9.C9_PRODUTO "
    cQry += "                      AND B1.D_E_L_E_T_ = ' ' "
    cQry += "               WHERE SC9.C9_FILIAL = '" + xFilial("SC9") + "' AND SC9.C9_CARGA = '" + cCarga + "' "
    cQry += "                 AND SC9.C9_SEQCAR = '" + cSeq + "' AND SC9.D_E_L_E_T_ = ' ' "
    cQry += "               GROUP BY C9_PEDIDO) C9 "
    cQry += "          ON C9.C9_PEDIDO = DAI.DAI_PEDIDO "
    cQry += "  WHERE DAI.DAI_FILIAL = '" + xFilial("DAI") + "' AND DAI.DAI_COD = '" + cCarga + "' "
    cQry += "    AND DAI.DAI_SEQCAR = '" + cSeq + "' "
    cQry += "    AND DAI.D_E_L_E_T_ = ' ' ) X "
    cQry += "   LEFT JOIN " + RetSqlName("SF2") + " F2 "
    cQry += "          ON F2.F2_FILIAL = '" + xFilial("SF2") + "' AND F2.F2_DOC = X.NOTA AND F2.F2_SERIE = X.SERIE "
    cQry += "         AND F2.F2_CLIENTE = X.CLIENTE AND F2.F2_LOJA = X.LOJA AND F2.D_E_L_E_T_ = ' ' "
    cQry += "  ORDER BY X.SEQ, X.PEDIDO "
    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())

        Do Case
            Case (cAlias)->TPFRETE == "C" ; cFrete := "CIF"
            Case (cAlias)->TPFRETE == "F" ; cFrete := "FOB"
            Case (cAlias)->TPFRETE == "T" ; cFrete := "Terceiros"
            Case (cAlias)->TPFRETE == "S" ; cFrete := "Sem frete"
            OtherWise                     ; cFrete := AllTrim((cAlias)->TPFRETE)
        EndCase

        aAdd(aPed, { (cAlias)->SEQ, (cAlias)->PEDIDO, (cAlias)->CLIENTE, (cAlias)->LOJA, AllTrim((cAlias)->NREDUZ), ;
                     AllTrim((cAlias)->MUN) + "/" + (cAlias)->EST, ;
                     AllTrim((cAlias)->VEND) + " " + AllTrim((cAlias)->NOMVEN), ;
                     AllTrim((cAlias)->CONDPAG) + " " + AllTrim((cAlias)->DESCPAG), ;
                     cFrete, (cAlias)->QTD, (cAlias)->PESO, (cAlias)->VALOR, ;
                     IIf(Empty((cAlias)->NOTA), "", AllTrim((cAlias)->NOTA) + "/" + AllTrim((cAlias)->SERIE)), ;
                     IIf(Empty((cAlias)->NOTA), "Nao faturado", ZDescFimp((cAlias)->FIMP)), ;
                     (cAlias)->FIMP })
        (cAlias)->(DbSkip())
    EndDo
    (cAlias)->(DbCloseArea())

Return aPed

//==================================================================
// MONITOR (situacao das notas da carga no TSS / Sefaz)
//==================================================================

// Botao "Monitor": notas da carga posicionada, com o retorno da Sefaz
User Function ZPFMON()

    Local cCarga := (cAlsTmp)->TR_CARGA
    Local cSeq   := (cAlsTmp)->TR_SEQCAR
    Local aNfs   := {}
    Local oDlg   := Nil
    Local oLbx   := Nil
    Local cCab   := ""

    If Empty(cCarga)
        MsgInfo("Posicione em uma carga (clique na linha) e tente de novo.", "Monitor")
        Return
    EndIf

    If (cAlsTmp)->TR_QTDNF == 0
        MsgInfo("A carga " + AllTrim(cCarga) + " ainda nao foi faturada.", "Monitor")
        Return
    EndIf

    FWMsgRun(, {|| aNfs := ZMonCarga(cCarga, cSeq) }, "Aguarde", "Consultando a situacao das notas no TSS...")

    If Empty(aNfs)
        MsgInfo("Nenhuma nota encontrada na carga " + AllTrim(cCarga) + ".", "Monitor")
        Return
    EndIf

    cCab := "Carga " + AllTrim(cCarga) + IIf(Empty(cSeq), "", " / seq. " + AllTrim(cSeq)) + ;
            "   -   " + cValToChar(Len(aNfs)) + " nota(s)"

    DEFINE MSDIALOG oDlg TITLE "Monitor das notas da carga" FROM 0, 0 TO 460, 1150 PIXEL

    @ 005, 005 SAY cCab SIZE 560, 10 OF oDlg PIXEL

    @ 018, 005 LISTBOX oLbx FIELDS HEADER "Nota", "Serie", "Cliente", "Nome", "Situacao no Protheus", ;
               "Cod. Sefaz", "Mensagem da Sefaz", "Protocolo", "Recomendacao" ;
               SIZE 565, 180 OF oDlg PIXEL

    oLbx:SetArray(aNfs)
    oLbx:bLine := {|| { aNfs[oLbx:nAt,1], aNfs[oLbx:nAt,2], aNfs[oLbx:nAt,3], aNfs[oLbx:nAt,4], aNfs[oLbx:nAt,5], ;
                        aNfs[oLbx:nAt,6], aNfs[oLbx:nAt,7], aNfs[oLbx:nAt,8], aNfs[oLbx:nAt,9] } }

    @ 208, 460 BUTTON "Atualizar" SIZE 50, 13 OF oDlg PIXEL ;
               ACTION (FWMsgRun(, {|| aNfs := ZMonCarga(cCarga, cSeq) }, "Aguarde", "Consultando..."), ;
                       oLbx:SetArray(aNfs), oLbx:Refresh())
    @ 208, 520 BUTTON "Fechar"    SIZE 50, 13 OF oDlg PIXEL ACTION oDlg:End()

    ACTIVATE MSDIALOG oDlg CENTERED

    // A situacao pode ter mudado: atualiza a cor das cargas
    U_ZPFATU()

Return

//------------------------------------------------------------------
// Notas da carga com o ultimo retorno da Sefaz guardado no TSS (MonitorFaixa,
// a mesma consulta que o danfeii usa).
// Linha: {nota, serie, cliente, nome, situacao Protheus, cod. Sefaz,
//         mensagem Sefaz, protocolo, recomendacao}
Static Function ZMonCarga(cCarga, cSeq)

    Local aNfs    := {}
    Local cAlias  := ""
    Local cQry    := ""
    Local cIdEnt  := ""
    Local cUrlTss := AllTrim(SuperGetMV("MV_SPEDURL", .F., ""))
    Local oWs     := Nil
    Local aMon    := {}
    Local nI

    cQry := " SELECT F2.F2_DOC, F2.F2_SERIE, F2.F2_CLIENTE, F2.F2_LOJA, F2.F2_FIMP, "
    cQry += "        COALESCE(A1.A1_NREDUZ, ' ') AS NREDUZ "
    cQry += "   FROM " + RetSqlName("SF2") + " F2 "
    cQry += "   LEFT JOIN " + RetSqlName("SA1") + " A1 "
    cQry += "          ON A1.A1_FILIAL = '" + xFilial("SA1") + "' AND A1.A1_COD = F2.F2_CLIENTE "
    cQry += "         AND A1.A1_LOJA = F2.F2_LOJA AND A1.D_E_L_E_T_ = ' ' "
    cQry += "  WHERE F2.F2_FILIAL = '" + xFilial("SF2") + "' AND F2.F2_CARGA = '" + cCarga + "' "
    cQry += "    AND F2.F2_SEQCAR = '" + cSeq + "' AND F2.D_E_L_E_T_ = ' ' "
    cQry += "  ORDER BY F2.F2_DOC "
    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())
        aAdd(aNfs, { (cAlias)->F2_DOC, (cAlias)->F2_SERIE, (cAlias)->F2_CLIENTE + "/" + (cAlias)->F2_LOJA, ;
                     AllTrim((cAlias)->NREDUZ), ZDescFimp((cAlias)->F2_FIMP), "", "", "", "" })
        (cAlias)->(DbSkip())
    EndDo
    (cAlias)->(DbCloseArea())

    If Empty(aNfs)
        Return aNfs
    EndIf

    If !FindFunction("RetIdEnti") .Or. Empty(cUrlTss)
        aEval(aNfs, {|x| x[7] := "TSS nao configurado (MV_SPEDURL / RetIdEnti)"})
        Return aNfs
    EndIf
    cIdEnt := RetIdEnti()

    oWs := WSNFeSBRA():New()
    oWs:cUSERTOKEN := "TOTVS"
    oWs:cID_ENT    := cIdEnt
    oWs:_URL       := cUrlTss + "/NFeSBRA.apw"

    For nI := 1 To Len(aNfs)
        aMon := ZMonNota(oWs, aNfs[nI,2] + aNfs[nI,1])   // mesma chave usada pela SPEDNFE
        aNfs[nI,6] := aMon[1]
        aNfs[nI,7] := aMon[2]
        aNfs[nI,8] := aMon[3]
        aNfs[nI,9] := aMon[4]
    Next nI

Return aNfs

//------------------------------------------------------------------
// Ultimo retorno de uma nota no TSS: {cod. Sefaz, mensagem, protocolo, recomendacao}
Static Function ZMonNota(oWs, cId)

    Local aRet  := {"", "", "", ""}
    Local aLote := {}
    Local oNf   := Nil
    Local bErro := ErrorBlock({|e| Break(e)})

    Begin Sequence
        oWs:cIdInicial := cId
        oWs:cIdFinal   := cId

        If !oWs:MONITORFAIXA()
            aRet[2] := "Falha na consulta ao TSS: " + AllTrim(GetWSCError())
            Break
        EndIf

        If Empty(oWs:oWsMonitorFaixaResult:OWSMONITORNFE)
            aRet[2] := "Nota nao encontrada no TSS"
            Break
        EndIf

        oNf     := oWs:oWsMonitorFaixaResult:OWSMONITORNFE[1]
        aRet[3] := ZWsProp(oNf, "CPROTOCOLO")
        aRet[4] := ZWsProp(oNf, "CRECOMENDACAO")

        aLote := oNf:OWSERRO:OWSLOTENFE
        If !Empty(aLote)
            aRet[1] := ZWsProp(aTail(aLote), "CCODRETNFE")
            aRet[2] := ZWsProp(aTail(aLote), "CMSGRETNFE")
        EndIf
    Recover
        If Empty(aRet[2])
            aRet[2] := "Retorno do TSS em formato inesperado"
        EndIf
    End Sequence

    ErrorBlock(bErro)

Return aRet

// Le uma propriedade de um objeto do WebService sem derrubar a rotina se ela
// nao existir nesta versao do TSS
Static Function ZWsProp(oObj, cProp)

    Local xRet  := ""
    Local bErro := ErrorBlock({|e| Break(e)})

    Begin Sequence
        xRet := Eval(&("{|o| o:" + cProp + "}"), oObj)
    Recover
        xRet := ""
    End Sequence

    ErrorBlock(bErro)

Return IIf(ValType(xRet) == "C", AllTrim(xRet), "")

//==================================================================
// PESQUISAR PEDIDO
//==================================================================

// Botao "Pesquisar pedido": abre a tela padrao de visualizacao do pedido de
// venda e, na volta, posiciona o painel na carga do pedido, se estiver na lista.
User Function ZPFPED()

    Local cPed   := ""
    Local cAlias := ""
    Local cCarga := ""

    cPed := AllTrim(FWInputBox("Numero do pedido de venda", ""))
    If Empty(cPed)
        Return
    EndIf
    cPed := PadL(cPed, TamSX3("C5_NUM")[1], "0")

    If !ZVisPed(cPed)
        Return
    EndIf

    // Carga do pedido (primeira encontrada na liberacao)
    cAlias := ZAbreQry(" SELECT MAX(C9_CARGA + C9_SEQCAR) AS CARGA FROM " + RetSqlName("SC9") + ;
                       "  WHERE C9_FILIAL = '" + xFilial("SC9") + "' AND C9_PEDIDO = '" + cPed + "' " + ;
                       "    AND C9_CARGA <> ' ' AND D_E_L_E_T_ = ' ' ")
    If !(cAlias)->(Eof())
        cCarga := (cAlias)->CARGA
    EndIf
    (cAlias)->(DbCloseArea())

    If !Empty(cCarga)
        (cAlsTmp)->(DbSetOrder(1))
        If (cAlsTmp)->(DbSeek(cCarga))
            oMark:Refresh()
        Else
            (cAlsTmp)->(DbGoTop())
            MsgInfo("A carga " + AllTrim(Left(cCarga, TamSX3("DAK_COD")[1])) + " deste pedido nao esta na lista (fora do filtro do painel).", "Pesquisar pedido")
        EndIf
    EndIf

Return

//------------------------------------------------------------------
// Visualizacao padrao do pedido de venda (MATA410, somente leitura).
// Usada pelo "Pesquisar pedido" e pelo "Visualizar carga".
Static Function ZVisPed(cPed)

    Local cFunAnt := FunName()
    Local aArea   := GetArea()

    SC5->(DbSetOrder(1))
    If !SC5->(DbSeek(xFilial("SC5") + cPed))
        MsgInfo("Pedido " + AllTrim(cPed) + " nao encontrado.", "Pedido de venda")
        RestArea(aArea)
        Return .F.
    EndIf

    DbSelectArea("SC5")
    SetFunName("MATA410")
    MatA410(Nil, Nil, Nil, Nil, "A410Visual")
    SetFunName(cFunAnt)

    RestArea(aArea)

Return .T.

//==================================================================
// GERACAO EM SEGUNDO PLANO (tela)
//==================================================================

// SmartClient pelo navegador? (5 = SmartClient HTML; o nome da lib contem
// "HTML" ate no SmartClient instalado, entao nao serve para isso)
Static Function ZEhHtml()

    Local cLib := ""

Return GetRemoteType(@cLib) == 5

// Escolha da pasta de destino. Pelo navegador nao ha escolha de pasta: cada
// arquivo vira um download. Retorna .F. se o usuario cancelar.
Static Function ZPasta(lHtml, cLocal)

    If lHtml
        Return .T.
    EndIf

    // 16 = GETF_LOCALHARD, 128 = GETF_RETDIRECTORY
    cLocal := cGetFile("", "Pasta para salvar os documentos", 0, "C:\", .F., 16 + 128, .T.)
    If Empty(cLocal)
        MsgInfo("Nenhuma pasta selecionada. Nada foi gerado.", "Atencao")
        Return .F.
    EndIf
    If Right(cLocal, 1) <> "\"
        cLocal += "\"
    EndIf

Return .T.

// Pasta de trabalho no servidor, uma por geracao
Static Function ZDirExec()

    Local cBase := "\spool\fatcarga\"
    Local cExec := cBase + AllTrim(RetCodUsr()) + "_" + DToS(Date()) + "_" + StrTran(Time(), ":", "") + "\"

    ZMkDir(cBase)
    ZMkDir(cExec)

Return cExec

// Roda a geracao na outra sessao e devolve as mensagens do resumo
Static Function ZRodaJob(cModo, cParam, cExec, cBolRecs, lXml, cMsg)

    Local cRet  := ""
    Local aLog  := {}
    Local aLin  := {}
    Local nI

    FWMsgRun(, {|| cRet := StartJob("U_ZPFJOB", GetEnvServer(), .T., cEmpAnt, cFilAnt, cModo, cParam, cExec, ;
                                    RetCodUsr(), cBolRecs, lXml) }, "Aguarde", cMsg)

    If ValType(cRet) <> "C" .Or. Empty(cRet)
        aAdd(aLog, "A geracao em segundo plano nao retornou resultado. Verifique o console.log do servidor.")
    Else
        aLin := StrTokArr2(cRet, CRLF, .F.)
        For nI := 1 To Len(aLin)
            aAdd(aLog, aLin[nI])
        Next nI
    EndIf

Return aLog

// Copia os arquivos gerados para a maquina do usuario e limpa o servidor
Static Function ZFinaliza(cExec, lHtml, cLocal, aLog)

    Local aFiles := {}

    ZListaArq(cExec, @aFiles)
    If !Empty(aFiles)
        ZEntrega(aFiles, lHtml, cLocal)
    EndIf
    aEval(aFiles, {|x| FErase(x)})
    DirRemove(cExec)

Return

//==================================================================
// GERACAO EM SEGUNDO PLANO (sessao do servidor, sem tela)
//==================================================================

//------------------------------------------------------------------
// Sessao separada (StartJob). cModo:
//   CARGA: XML, DANFE, boletos e romaneio das cargas de cParam
//   DANFE: DANFE (e XML, se lXml) das notas de cParam
// Retorna texto com as mensagens do resumo, uma por linha. Se der erro no
// meio, a descricao do erro tambem volta para a tela.
User Function ZPFJOB(cEmp, cFil, cModo, cParam, cExec, cUser, cBolRecs, lXml)

    Local aLog  := {}
    Local cRet  := ""
    Local oErro := Nil
    Local bErro := ErrorBlock({|oErr| oErro := oErr, Break(oErr)})

    // Variaveis que o U_DANFEProc (danfeii.prw) espera encontrar. As perguntas
    // do grupo NFSIGW (MV_PAR01 a 08) sao preenchidas a cada nota no ZDanfeAdd.
    Private nConsNeg := 0.4
    Private nConsTex := 0.5
    Private oRetNF   := Nil
    Private MV_PAR01, MV_PAR02, MV_PAR03, MV_PAR04, MV_PAR05, MV_PAR06, MV_PAR07, MV_PAR08

    Default cUser    := ""
    Default cBolRecs := ""
    Default lXml     := .T.

    RpcSetType(3)                    // nao consome licenca
    If !RpcSetEnv(cEmp, cFil, , , "OMS")
        ErrorBlock(bErro)
        Return "Nao foi possivel abrir o ambiente da empresa " + cEmp + "/" + cFil + " para a geracao."
    EndIf

    Begin Sequence
        If cModo == "DANFE"
            ZGerarDanfe(cParam, cExec, lXml, @aLog)
        Else
            ZGerar(cParam, cExec, cUser, cBolRecs, @aLog)
        EndIf
    Recover
        aAdd(aLog, "ERRO durante a geracao: " + IIf(oErro <> Nil, AllTrim(oErro:Description), "motivo nao identificado") + ;
                   ". Os documentos podem estar incompletos (pilha do erro no console.log do servidor).")
        If oErro <> Nil
            ConOut("ZPAINFAT/ZPFJOB - erro na geracao: " + oErro:Description + CRLF + oErro:ErrorStack)
        EndIf
    End Sequence

    ErrorBlock(bErro)
    RpcClearEnv()

    aEval(aLog, {|x| cRet += x + CRLF})

Return cRet

//------------------------------------------------------------------
// Geracao por carga (sem tela)
Static Function ZGerar(cParam, cExec, cUser, cBolRecs, aLog)

    Local cStamp   := DToS(Date()) + "_" + StrTran(Time(), ":", "")
    Local nTamCod  := TamSX3("DAK_COD")[1]
    Local aTok     := StrTokArr(cParam, "|")
    Local cIdEnt   := ""
    Local cUrlTss  := AllTrim(SuperGetMV("MV_SPEDURL", .F., ""))
    Local oDanfe   := Nil
    Local nDanfes  := 0
    Local aBolRecs := {}           // RECNOs da SE1 escolhidos na tela
    Local aBolNFs  := {}           // numeros das notas com boleto (nome do PDF)
    Local aRecTok  := StrTokArr(cBolRecs, ",")
    Local cNF      := ""
    Local nI

    If !FindFunction("RetIdEnti")
        aAdd(aLog, "Funcao RetIdEnti nao encontrada no RPO. Verificar com a TI.")
        Return
    EndIf
    cIdEnt := RetIdEnti()

    // Um unico PDF com os DANFEs de todas as notas desta geracao
    If ExistBlock("DANFEProc")
        oDanfe := ZNovoPdf("DANFES_" + cStamp, cExec, 78, 60)
    Else
        aAdd(aLog, "U_DANFEProc nao encontrado no RPO - DANFEs nao gerados.")
    EndIf

    For nI := 1 To Len(aTok)
        ZGeraCarga(Left(aTok[nI], nTamCod), SubStr(aTok[nI], nTamCod + 1), cExec, cIdEnt, cUrlTss, ;
                   @aLog, oDanfe, @nDanfes)
    Next nI

    // Fecha o PDF de DANFEs
    If oDanfe <> Nil
        If nDanfes > 0
            oDanfe:Print()
        EndIf
        FreeObj(oDanfe)
        oDanfe := Nil
    EndIf

    // Boletos escolhidos na tela, em um unico PDF. O nome do arquivo leva os
    // numeros das notas (sem zeros a esquerda), sem repetir.
    For nI := 1 To Len(aRecTok)
        SE1->(DbGoTo(Val(aRecTok[nI])))
        If !SE1->(Eof())
            aAdd(aBolRecs, SE1->(RecNo()))
            cNF := cValToChar(Val(SE1->E1_NUM))
            If aScan(aBolNFs, cNF) == 0
                aAdd(aBolNFs, cNF)
            EndIf
        EndIf
    Next nI

    If !Empty(aBolRecs)
        ZGeraBoletos(aBolRecs, aBolNFs, cExec, cStamp, cUser, @aLog)
    EndIf

Return

//------------------------------------------------------------------
// Geracao de DANFE avulso (sem tela). cParam: itens "doc + serie + chave"
// separados por "|", com doc e serie no tamanho do dicionario.
// Sai um PDF "DANFE - NFs <notas>.pdf" e, se lXml, um XML por nota.
Static Function ZGerarDanfe(cParam, cExec, lXml, aLog)

    Local cStamp  := DToS(Date()) + "_" + StrTran(Time(), ":", "")
    Local nTamDoc := TamSX3("F2_DOC")[1]
    Local nTamSer := TamSX3("F2_SERIE")[1]
    Local aTok    := StrTokArr(cParam, "|")
    Local cIdEnt  := ""
    Local cUrlTss := AllTrim(SuperGetMV("MV_SPEDURL", .F., ""))
    Local cTmp    := "dnftmp_" + cStamp
    Local oDanfe  := Nil
    Local aNFs    := {}
    Local cDoc    := ""
    Local cSer    := ""
    Local cChave  := ""
    Local nI

    If !FindFunction("RetIdEnti")
        aAdd(aLog, "Funcao RetIdEnti nao encontrada no RPO. Verificar com a TI.")
        Return
    EndIf
    cIdEnt := RetIdEnti()

    If !ExistBlock("DANFEProc")
        aAdd(aLog, "U_DANFEProc nao encontrado no RPO - DANFE nao gerado.")
        Return
    EndIf

    oDanfe := ZNovoPdf(cTmp, cExec, 78, 60)

    For nI := 1 To Len(aTok)
        cDoc   := Left(aTok[nI], nTamDoc)
        cSer   := SubStr(aTok[nI], nTamDoc + 1, nTamSer)
        cChave := SubStr(aTok[nI], nTamDoc + nTamSer + 1)

        If ZDanfeAdd(@oDanfe, cDoc, cSer, cIdEnt)
            aAdd(aNFs, cValToChar(Val(cDoc)))
        Else
            aAdd(aLog, "DANFE nao gerado - nota " + AllTrim(cDoc))
        EndIf

        If lXml .And. !ZGeraXml(cDoc, cSer, cChave, cIdEnt, cUrlTss, cExec)
            aAdd(aLog, "Falha no XML da nota " + AllTrim(cDoc))
        EndIf
    Next nI

    If !Empty(aNFs)
        oDanfe:Print()
    EndIf
    FreeObj(oDanfe)
    oDanfe := Nil

    If !Empty(aNFs)
        ZRenomeia(cExec, cTmp, "DANFE - NFs " + ZListaNFs(aNFs) + ".pdf", cValToChar(Len(aNFs)) + " DANFE(s)", @aLog)
    EndIf

Return

//------------------------------------------------------------------
// Objeto de impressao em PDF gravado no servidor, sem tela e sem visualizar.
// Usado para os PDFs de DANFEs e de boletos.
Static Function ZNovoPdf(cArq, cDir, nResol, nMargem)

    Local oPdf := Nil

    // New(cArquivo, nDevice, lAdjustToLegacy, cPathInServer, lDisableSetup,
    //     lTReport, oPrintSetup, cPrinter, lServer, lPDFAsPNG, lRaw, lViewPDF)
    oPdf := FWMSPrinter():New(cArq, 6 /*IMP_PDF*/, .F., cDir, .T., , , , .T., , , .F.)
    oPdf:SetResolution(nResol)
    oPdf:SetPortrait()
    oPdf:SetPaperSize(9 /*DMPAPER_A4*/)
    oPdf:SetMargin(nMargem, nMargem, nMargem, nMargem)
    oPdf:lServer  := .T.
    oPdf:nDevice  := 6 /*IMP_PDF*/
    oPdf:cPathPDF := cDir

Return oPdf

//------------------------------------------------------------------
// Gera os documentos de uma carga. Retorna .T. se gerou tudo.
//  - XML: um arquivo por nota
//  - DANFE: paginas adicionadas ao PDF unico (oDanfe)
//  - Conferencia + romaneio: um PDF por carga
Static Function ZGeraCarga(cCarga, cSeq, cDir, cIdEnt, cUrlTss, aLog, oDanfe, nDanfes)

    Local cAlias := ""
    Local cQry   := ""
    Local aNotas := {}             // {nota, serie, cliente, loja, chave}
    Local lOk    := .T.
    Local cTxt   := "Carga " + AllTrim(cCarga) + ": "
    Local nPend  := 0
    Local nI

    cQry := " SELECT F2_DOC, F2_SERIE, F2_CLIENTE, F2_LOJA, F2_FIMP, F2_CHVNFE "
    cQry += "   FROM " + RetSqlName("SF2")
    cQry += "  WHERE F2_FILIAL = '" + xFilial("SF2") + "' "
    cQry += "    AND F2_CARGA  = '" + cCarga + "' "
    cQry += "    AND F2_SEQCAR = '" + cSeq + "' "
    cQry += "    AND D_E_L_E_T_ = ' ' "
    cQry += "  ORDER BY F2_DOC "
    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())
        aAdd(aNotas, {(cAlias)->F2_DOC, (cAlias)->F2_SERIE, (cAlias)->F2_CLIENTE, (cAlias)->F2_LOJA, ;
                      AllTrim((cAlias)->F2_CHVNFE)})
        If (cAlias)->F2_FIMP <> "S"
            nPend++
        EndIf
        (cAlias)->(DbSkip())
    EndDo
    (cAlias)->(DbCloseArea())

    If Empty(aNotas)
        aAdd(aLog, cTxt + "sem notas faturadas - ignorada.")
        Return .F.
    EndIf

    If nPend > 0
        aAdd(aLog, cTxt + cValToChar(nPend) + " nota(s) ainda nao autorizada(s) - carga ignorada. Veja o Monitor.")
        Return .F.
    EndIf

    For nI := 1 To Len(aNotas)

        // XML (direto do TSS)
        If !ZGeraXml(aNotas[nI,1], aNotas[nI,2], aNotas[nI,5], cIdEnt, cUrlTss, cDir)
            aAdd(aLog, cTxt + "falha no XML da nota " + AllTrim(aNotas[nI,1]))
            lOk := .F.
        EndIf

        // DANFE
        If oDanfe <> Nil
            If ZDanfeAdd(@oDanfe, aNotas[nI,1], aNotas[nI,2], cIdEnt)
                nDanfes++
            Else
                aAdd(aLog, cTxt + "DANFE nao gerado - nota " + AllTrim(aNotas[nI,1]))
                lOk := .F.
            EndIf
        EndIf

    Next nI

    // Conferencia de carga (SIROMS02) + romaneio
    If !U_TSOMS03G(cCarga, cSeq, cDir, .T.)
        aAdd(aLog, cTxt + "romaneio nao gerado.")
        lOk := .F.
    EndIf

    If lOk
        aAdd(aLog, cTxt + "OK - " + cValToChar(Len(aNotas)) + " nota(s).")
    EndIf

Return lOk

//------------------------------------------------------------------
// XML autorizado (nfeProc = NFe + protocolo) buscado no TSS
Static Function ZGeraXml(cNota, cSerie, cChave, cIdEnt, cUrlTss, cDir)

    Local oWs     := Nil
    Local aRet    := {}
    Local cXml    := ""
    Local cProt   := ""
    Local cProc   := ""
    Local nPos    := 0

    oWs := WSNFeSBRA():New()
    oWs:cUSERTOKEN        := "TOTVS"
    oWs:cID_ENT           := cIdEnt
    oWs:_URL              := cUrlTss + "/NFeSBRA.apw"
    oWs:nDIASPARAEXCLUSAO := 0
    oWs:oWSNFEID          := NFESBRA_NFES2():New()
    oWs:oWSNFEID:oWSNotas := NFESBRA_ARRAYOFNFESID2():New()
    aAdd(oWs:oWSNFEID:oWSNotas:oWSNFESID2, NFESBRA_NFESID2():New())
    aTail(oWs:oWSNFEID:oWSNotas:oWSNFESID2):cID := cSerie + cNota   // mesma chave usada pela SPEDNFE

    If !oWs:RetornaNotas()
        ConOut("ZPAINFAT - RetornaNotas: " + GetWSCError())
        Return .F.
    EndIf

    aRet := oWs:oWsRetornaNotasResult:OWSNOTAS:OWSNFES3
    If Empty(aRet)
        Return .F.
    EndIf

    cXml  := aRet[1]:oWSNFe:cXML
    cProt := aRet[1]:oWSNFe:cXMLPROT

    If Empty(cXml) .Or. Empty(cProt)
        Return .F.
    EndIf

    // Remove cabecalho <?xml ... ?> se vier no meio
    If (nPos := At("?>", cXml)) > 0 .And. Left(LTrim(cXml), 5) == "<?xml"
        cXml := SubStr(cXml, nPos + 2)
    EndIf

    cProc := '<?xml version="1.0" encoding="UTF-8"?>'
    cProc += '<nfeProc xmlns="http://www.portalfiscal.inf.br/nfe" versao="4.00">'
    cProc += cXml + cProt
    cProc += '</nfeProc>'

    If Empty(cChave)
        cChave := AllTrim(cSerie) + "_" + AllTrim(cNota)
    EndIf

Return MemoWrite(cDir + cChave + "-procNFe.xml", cProc)

//------------------------------------------------------------------
// Acrescenta o DANFE (retrato) de uma nota ao PDF, usando o U_DANFEProc do
// danfeii.prw. O Print() e feito por quem criou o PDF, depois da ultima nota.
// Chamamos o DANFEProc direto (e nao o U_PrtNfeSef) porque o PrtNfeSef executa
// Pergunte("NFSIGW"), que abre tela ou usa os ultimos valores salvos do usuario.
Static Function ZDanfeAdd(oDanfe, cNota, cSerie, cIdEnt)

    Local lExistNfe := .F.

    // O DANFEProc altera o MV_PAR01: todos sao preenchidos de novo a cada nota
    MV_PAR01 := cNota          // Nota de
    MV_PAR02 := cNota          // Nota ate
    MV_PAR03 := cSerie         // Serie
    MV_PAR04 := 2              // Operacao: 2 = saida
    MV_PAR05 := 2              // Frente e verso: 2 = nao (com 1, as folhas 2+ so usam metade da pagina)
    MV_PAR06 := 2              // DANFE simplificado: 2 = nao
    MV_PAR07 := CToD("")       // Emissao de (vazio = sem filtro)
    MV_PAR08 := CToD("")       // Emissao ate

    U_DANFEProc(@oDanfe, .F., cIdEnt, Nil, Nil, @lExistNfe, .F.)

Return lExistNfe

//------------------------------------------------------------------
// Gera o PDF unico de boletos: "BOLETOS - NFs 81713, 81714.pdf"
Static Function ZGeraBoletos(aBolRecs, aBolNFs, cDir, cStamp, cUser, aLog)

    Local oBol    := Nil
    Local cTmp    := "boltmp_" + cStamp
    Local aCfg    := {ZP_BOL_BANCO, ZP_BOL_AGENCIA, ZP_BOL_CONTA, ZP_BOL_SUBCTA, ZP_BOL_CART, ;
                      ZP_BOL_LOGO, ZP_BOL_MULTA, ZP_BOL_JUROS, cUser}
    Local nQtd    := 0

    If !ExistBlock("FXBOL002A")
        aAdd(aLog, "Boletos: U_FXBOL002A nao encontrado no RPO (compilar o FXBOL002.prw).")
        Return
    EndIf

    oBol := ZNovoPdf(cTmp, cDir, 72, 10)
    nQtd := U_FXBOL002A(oBol, aBolRecs, aCfg, @aLog)

    If ValType(nQtd) <> "N" .Or. nQtd == 0
        FreeObj(oBol)
        aAdd(aLog, "Boletos: nenhum boleto gerado.")
        Return
    EndIf

    oBol:Print()
    FreeObj(oBol)

    ZRenomeia(cDir, cTmp, "BOLETOS - NFs " + ZListaNFs(aBolNFs) + ".pdf", cValToChar(nQtd) + " boleto(s)", @aLog)

Return

//------------------------------------------------------------------
// Numeros das notas para o nome do arquivo. Muitas notas estourariam o
// limite de caminho do Windows: nesse caso usa a primeira, a ultima e a quantidade.
Static Function ZListaNFs(aNFs)

    Local cLista := ""

    aEval(aNFs, {|x| cLista += IIf(Empty(cLista), "", ", ") + x})
    If Len(cLista) > 150
        cLista := aNFs[1] + " a " + aTail(aNFs) + " (" + cValToChar(Len(aNFs)) + " notas)"
    EndIf

Return cLista

// O PDF sai com o nome temporario; renomeia para o nome final
Static Function ZRenomeia(cDir, cTmp, cNome, cQtd, aLog)

    Local aArq := Directory(cDir + cTmp + "*.pdf")

    If Empty(aArq)
        aAdd(aLog, cQtd + " gerado(s), mas o arquivo PDF nao foi encontrado apos a impressao.")
    ElseIf FRename(cDir + aArq[1,1], cDir + cNome) == 0
        aAdd(aLog, cQtd + " em '" + cNome + "'.")
    Else
        aAdd(aLog, cQtd + " gerado(s), mas nao foi possivel renomear o arquivo.")
    EndIf

Return

//------------------------------------------------------------------
// Entrega os arquivos na maquina do usuario: pasta ja escolhida (SmartClient
// instalado) ou um download por arquivo (SmartClient pelo navegador)
Static Function ZEntrega(aFiles, lHtml, cLocal)

    Local nOk := 0
    Local nI

    If lHtml
        For nI := 1 To Len(aFiles)
            If CpyS2TW(aFiles[nI], .T.) == 0
                nOk++
            EndIf
        Next nI
        MsgInfo(cValToChar(nOk) + " arquivo(s) enviados para a pasta de downloads do navegador.", "Concluido")
        Return
    EndIf

    For nI := 1 To Len(aFiles)
        If CpyS2T(aFiles[nI], cLocal)
            nOk++
        EndIf
    Next nI

    MsgInfo(cValToChar(nOk) + " de " + cValToChar(Len(aFiles)) + " arquivo(s) salvos em " + cLocal, "Concluido")

Return

//------------------------------------------------------------------
// Lista os PDFs e XMLs gerados; apaga o resto (o FWMSPrinter deixa .rel de spool)
Static Function ZListaArq(cDir, aFiles)

    Local aDir := Directory(cDir + "*.*")
    Local cExt := ""
    Local nI

    For nI := 1 To Len(aDir)
        cExt := Upper(Right(AllTrim(aDir[nI,1]), 4))
        If cExt == ".PDF" .Or. cExt == ".XML"
            aAdd(aFiles, cDir + aDir[nI,1])
        Else
            FErase(cDir + aDir[nI,1])
        EndIf
    Next nI

Return

//------------------------------------------------------------------
// Descricao da situacao da nota (F2_FIMP)
Static Function ZDescFimp(cFimp)

    Do Case
        Case cFimp == "S" ; Return "Autorizada"
        Case cFimp == "T" ; Return "Transmitida - aguardando retorno"
        Case cFimp == "N" ; Return "Rejeitada / nao autorizada"
        Case cFimp == "D" ; Return "Denegada"
    EndCase

Return "Nao transmitida"

Static Function ZMkDir(cDir)
    If !ExistDir(cDir)
        MakeDir(cDir)
    EndIf
Return

Static Function ZShowLog(aLog)

    Local cMsg := ""

    aEval(aLog, {|x| cMsg += x + CRLF})
    If !Empty(cMsg)
        MsgInfo(cMsg, "Resumo")
    EndIf

Return
