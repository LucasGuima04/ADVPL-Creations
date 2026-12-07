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
       - relCargas1_<carga>_<hora>.pdf   romaneio + conferencia, um por carga
  4) "Imprimir boletos": abre o IMPRIMEBOL para reimpressao manual
  5) "Gerar individual": escolhe quais documentos gerar
  6) "Pesquisar pedido": abre a visualizacao do pedido (MATA410) e posiciona na carga dele

Como as partes conversam:
  - A geracao roda em outra sessao do servidor (StartJob -> U_ZPFJOB); a tela so
    espera e depois copia os arquivos para a maquina do usuario.
  - O MATA460B roda com a tela do painel FECHADA: o botao fecha a tela, o
    U_ZPAINFAT chama o MATA460B e reabre o painel na volta (ver U_ZPAINFAT).

Legenda:
  Branco  = carga montada, ainda sem nota
  Amarelo = faturada, aguardando autorizacao da Sefaz
  Verde   = todas as notas autorizadas (liberada para gerar)
  Azul    = documentos ja gerados desde que o painel foi aberto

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
Static cAcao    := ""          // acao pedida pela tela para rodar com o painel fechado
Static aGerados := {}          // cargas com documentos ja gerados (legenda azul)

// Boleto automatico (FXBOL002 / U_FXBOL002A)
#Define ZP_BOL_BANCO   "341"
#Define ZP_BOL_AGENCIA "7372"
#Define ZP_BOL_CONTA   "19751"
#Define ZP_BOL_SUBCTA  "003"
#Define ZP_BOL_CART    "109"
#Define ZP_BOL_MULTA   2          // % de multa impresso nas instrucoes
#Define ZP_BOL_JUROS   1          // % de juros ao mes (impresso como valor ao dia = % / 30)
#Define ZP_BOL_LOGO    "\boletos_totvsip\logotipos\logo_itau.bmp"

User Function ZPAINFAT()

    Local cFunAnt := ""

    If !ZPerg()
        Return
    EndIf

    aGerados := {}

    // A tela e montada dentro de um laco. Quando o usuario pede "Faturar carga",
    // a tela e a tabela temporaria sao destruidas, o MATA460B roda sozinho (como
    // se fosse aberto pelo menu) e o painel e montado de novo, ja atualizado.
    // Motivo: com a tela do painel aberta, o MATA460B deixava de faturar depois
    // de um "Gerar documentos"; fechar e abrir o painel sempre resolveu.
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

    If !ParamBox(aPergs, "Painel de Documentos por Carga", @aRet)
        Return .F.
    EndIf

    dParDe  := aRet[1]
    dParAte := aRet[2]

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

// Chave da carga usada na lista de cargas ja geradas
Static Function ZChave(cCarga, cSeq)
Return AllTrim(cCarga) + "|" + AllTrim(cSeq)

//------------------------------------------------------------------
// Carrega as cargas do periodo com a contagem de notas e autorizadas
Static Function ZCarrega()

    Local cAlias  := ""
    Local cQry    := ""
    Local cSF2    := RetSqlName("SF2")
    Local cFilF2  := xFilial("SF2")
    Local cStatus := ""

    TCSqlExec("DELETE FROM " + oTmpTab:GetRealName())
    TCRefresh(oTmpTab:GetRealName())

    cQry += " SELECT DAK.DAK_COD, DAK.DAK_SEQCAR, DAK.DAK_DATA, DAK.DAK_PESO, DAK.DAK_VALOR, "
    cQry += "        COALESCE(SA4.A4_NREDUZ, ' ') AS TRANSP, "
    cQry += "        (SELECT COUNT(*) FROM " + cSF2 + " F2 "
    cQry += "          WHERE F2.F2_FILIAL = '" + cFilF2 + "' AND F2.F2_CARGA = DAK.DAK_COD "
    cQry += "            AND F2.F2_SEQCAR = DAK.DAK_SEQCAR AND F2.D_E_L_E_T_ = ' ') AS QTDNF, "
    cQry += "        (SELECT COUNT(*) FROM " + cSF2 + " F2 "
    cQry += "          WHERE F2.F2_FILIAL = '" + cFilF2 + "' AND F2.F2_CARGA = DAK.DAK_COD "
    cQry += "            AND F2.F2_SEQCAR = DAK.DAK_SEQCAR AND F2.F2_FIMP = 'S' "
    cQry += "            AND F2.D_E_L_E_T_ = ' ') AS QTDAUT "
    cQry += "   FROM " + RetSqlName("DAK") + " DAK "
    cQry += "   LEFT JOIN " + RetSqlName("SA4") + " SA4 "
    cQry += "          ON SA4.A4_FILIAL = '" + xFilial("SA4") + "' AND SA4.A4_COD = DAK.DAK_TRANSP "
    cQry += "         AND SA4.D_E_L_E_T_ = ' ' "
    cQry += "  WHERE DAK.DAK_FILIAL = '" + xFilial("DAK") + "' "
    cQry += "    AND DAK.DAK_DATA BETWEEN '" + DToS(dParDe) + "' AND '" + DToS(dParAte) + "' "
    cQry += "    AND DAK.D_E_L_E_T_ = ' ' "
    cQry += "  ORDER BY DAK.DAK_COD DESC, DAK.DAK_SEQCAR "

    cAlias := ZAbreQry(cQry)

    While !(cAlias)->(Eof())

        // sem nota / aguardando autorizacao / liberada / ja gerada
        Do Case
            Case (cAlias)->QTDNF == 0
                cStatus := "S"
            Case (cAlias)->QTDAUT < (cAlias)->QTDNF
                cStatus := "A"
            Case aScan(aGerados, ZChave((cAlias)->DAK_COD, (cAlias)->DAK_SEQCAR)) > 0
                cStatus := "G"
            OtherWise
                cStatus := "L"
        EndCase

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
    oMark:AddLegend("TR_STATUS == 'L'", "GREEN" , "Liberada para gerar documentos")
    oMark:AddLegend("TR_STATUS == 'G'", "BLUE"  , "Documentos gerados")

    oMark:Activate()

Return

//------------------------------------------------------------------
Static Function MenuDef()

    Local aRotina := {}

    ADD OPTION aRotina TITLE "Gerar documentos" ACTION "U_ZPFGER" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Atualizar"        ACTION "U_ZPFATU" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Faturar carga"    ACTION "U_ZPFFAT" OPERATION 3 ACCESS 0
    ADD OPTION aRotina TITLE "Imprimir boletos" ACTION "U_ZPFBOL" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Parametros"       ACTION "U_ZPFPAR" OPERATION 3 ACCESS 0
    ADD OPTION aRotina TITLE "Gerar individual" ACTION "U_ZPFTST" OPERATION 2 ACCESS 0
    ADD OPTION aRotina TITLE "Pesquisar pedido" ACTION "U_ZPFPED" OPERATION 2 ACCESS 0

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

//------------------------------------------------------------------
// Botao "Gerar documentos": gera tudo e copia para a maquina do usuario
User Function ZPFGER()
    ZGeraDocs("SSSSS")
Return

// Botao "Gerar individual": pergunta o que gerar (XML, DANFE, boletos,
// romaneio) e se copia para o computador. Usa MsgYesNo de proposito
// (nao mexe em nenhuma variavel de parametro).
User Function ZPFTST()

    Local aPerg := {"Gerar XML?", "Gerar DANFE?", "Gerar boletos?", "Gerar romaneio + conferencia?", ;
                    "Copiar os arquivos para o seu computador?"}
    Local cOpc  := ""
    Local nI

    For nI := 1 To Len(aPerg)
        cOpc += IIf(MsgYesNo(aPerg[nI], "Gerar individual (" + cValToChar(nI) + " de 5)"), "S", "N")
    Next nI

    ZGeraDocs(cOpc)

Return

// cOpc = 5 letras S/N: XML, DANFE, boletos, romaneio, copiar para o usuario
// Ordem: cargas marcadas -> pasta de destino -> escolha dos boletos -> geracao
Static Function ZGeraDocs(cOpc)

    Local aCargas  := {}           // {carga, sequencia, recno na temporaria}
    Local cBase    := "\spool\fatcarga\"
    Local cExec    := cBase + AllTrim(RetCodUsr()) + "_" + DToS(Date()) + "_" + StrTran(Time(), ":", "") + "\"
    Local cParam   := ""
    Local cRet     := ""
    Local cLib     := ""
    // Somente o tipo do remote decide (5 = SmartClient HTML). O nome da lib
    // contem "HTML" ate no SmartClient instalado, entao nao serve para isso.
    Local lHtml    := (GetRemoteType(@cLib) == 5)
    Local lCopiar  := SubStr(cOpc, 5, 1) == "S"
    Local cLocal   := ""           // pasta do usuario (SmartClient instalado)
    Local aTit     := {}           // titulos para a escolha dos boletos
    Local cBolRecs := ""           // RECNOs da SE1 escolhidos, separados por virgula
    Local aLinhas  := {}
    Local aLog     := {}
    Local aFiles   := {}
    Local nPos     := 0
    Local nI

    // Linha marcada = TR_OK preenchido (a temporaria e so desta tela)
    (cAlsTmp)->(DbGoTop())
    While !(cAlsTmp)->(Eof())
        If !Empty((cAlsTmp)->TR_OK)
            aAdd(aCargas, {(cAlsTmp)->TR_CARGA, (cAlsTmp)->TR_SEQCAR, (cAlsTmp)->(Recno())})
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

    // 1) Pasta de destino, antes de gerar. Pelo navegador nao ha escolha de
    //    pasta: cada arquivo vira um download.
    If lCopiar .And. !lHtml
        // 16 = GETF_LOCALHARD, 128 = GETF_RETDIRECTORY
        cLocal := cGetFile("", "Pasta para salvar os documentos", 0, "C:\", .F., 16 + 128, .T.)
        If Empty(cLocal)
            MsgInfo("Nenhuma pasta selecionada. Nada foi gerado.", "Atencao")
            Return
        EndIf
        If Right(cLocal, 1) <> "\"
            cLocal += "\"
        EndIf
    EndIf

    // 2) Escolha dos boletos (titulos das notas das cargas marcadas)
    If SubStr(cOpc, 3, 1) == "S"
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
    EndIf

    ZMkDir(cBase)
    ZMkDir(cExec)

    // 3) A geracao roda em outra sessao do servidor; os arquivos ficam em cExec
    FWMsgRun(, {|| cRet := StartJob("U_ZPFJOB", GetEnvServer(), .T., cEmpAnt, cFilAnt, cParam, cExec, RetCodUsr(), cOpc, cBolRecs) }, ;
             "Aguarde", "Gerando documentos de " + cValToChar(Len(aCargas)) + " carga(s)...")

    If ValType(cRet) <> "C" .Or. Empty(cRet)
        aAdd(aLog, "A geracao em segundo plano nao retornou resultado. Verifique o console.log do servidor.")
    Else
        aLinhas := StrTokArr2(cRet, CRLF, .F.)
        For nI := 1 To Len(aLinhas)
            If Left(aLinhas[nI], 4) == "#OK#"
                // carga gerada com sucesso: fica azul e e desmarcada
                nPos := aScan(aCargas, {|x| AllTrim(x[1] + x[2]) == AllTrim(SubStr(aLinhas[nI], 5))})
                If nPos > 0
                    aAdd(aGerados, ZChave(aCargas[nPos,1], aCargas[nPos,2]))
                    (cAlsTmp)->(DbGoTo(aCargas[nPos,3]))
                    RecLock(cAlsTmp, .F.)
                        (cAlsTmp)->TR_STATUS := "G"
                        (cAlsTmp)->TR_OK     := "  "
                    (cAlsTmp)->(MsUnlock())
                EndIf
            Else
                aAdd(aLog, aLinhas[nI])
            EndIf
        Next nI
        (cAlsTmp)->(DbGoTop())
    EndIf

    // 4) Copia os arquivos gerados para a maquina do usuario e limpa o servidor
    ZListaArq(cExec, @aFiles)
    If lCopiar
        If !Empty(aFiles)
            ZEntrega(aFiles, lHtml, cLocal)
        EndIf
        aEval(aFiles, {|x| FErase(x)})
        DirRemove(cExec)
    ElseIf Empty(aFiles)
        DirRemove(cExec)
    Else
        aAdd(aLog, cValToChar(Len(aFiles)) + " arquivo(s) deixados no servidor (nao copiados) em " + cExec)
    EndIf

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

//------------------------------------------------------------------
// Botao "Pesquisar pedido": abre a tela padrao de visualizacao do pedido de
// venda (MATA410: itens, observacoes, cliente, vendedor, mensagem da nota...)
// e, na volta, posiciona o painel na carga do pedido, se estiver na lista.
User Function ZPFPED()

    Local cPed    := ""
    Local cAlias  := ""
    Local cCarga  := ""
    Local cFunAnt := FunName()
    Local aArea   := GetArea()

    cPed := AllTrim(FWInputBox("Numero do pedido de venda", ""))
    If Empty(cPed)
        Return
    EndIf
    cPed := PadL(cPed, TamSX3("C5_NUM")[1], "0")

    SC5->(DbSetOrder(1))
    If !SC5->(DbSeek(xFilial("SC5") + cPed))
        MsgInfo("Pedido " + cPed + " nao encontrado.", "Pesquisar pedido")
        RestArea(aArea)
        Return
    EndIf

    // Visualizacao padrao do pedido posicionado (somente leitura)
    DbSelectArea("SC5")
    SetFunName("MATA410")
    MatA410(Nil, Nil, Nil, Nil, "A410Visual")
    SetFunName(cFunAnt)

    // Carga do pedido (primeira encontrada na liberacao)
    cAlias := ZAbreQry(" SELECT MAX(C9_CARGA + C9_SEQCAR) AS CARGA FROM " + RetSqlName("SC9") + ;
                       "  WHERE C9_FILIAL = '" + xFilial("SC9") + "' AND C9_PEDIDO = '" + cPed + "' " + ;
                       "    AND C9_CARGA <> ' ' AND D_E_L_E_T_ = ' ' ")
    If !(cAlias)->(Eof())
        cCarga := (cAlias)->CARGA
    EndIf
    (cAlias)->(DbCloseArea())

    RestArea(aArea)

    If !Empty(cCarga)
        (cAlsTmp)->(DbSetOrder(1))
        If (cAlsTmp)->(DbSeek(cCarga))
            oMark:Refresh()
        Else
            (cAlsTmp)->(DbGoTop())
            MsgInfo("A carga " + AllTrim(Left(cCarga, TamSX3("DAK_COD")[1])) + " deste pedido nao esta na lista (fora do periodo do painel).", "Pesquisar pedido")
        EndIf
    EndIf

Return

//------------------------------------------------------------------
// Sessao separada (StartJob) que gera XML, DANFE, boletos e romaneio.
// Retorna texto: uma linha "#OK#<carga+seq>" para cada carga gerada;
// as demais linhas sao mensagens para o resumo da tela.
// Se der erro no meio, o que ja foi gerado e a descricao do erro voltam
// para a tela (nao e preciso procurar no console.log).
User Function ZPFJOB(cEmp, cFil, cParam, cExec, cUser, cOpc, cBolRecs)

    Local aOk   := {}
    Local aLog  := {}
    Local cRet  := ""
    Local oErro := Nil
    Local bErro := ErrorBlock({|oErr| oErro := oErr, Break(oErr)})

    Default cUser := ""
    Default cOpc     := "SSSS"
    Default cBolRecs := ""

    RpcSetType(3)                    // nao consome licenca
    If !RpcSetEnv(cEmp, cFil, , , "OMS")
        ErrorBlock(bErro)
        Return "Nao foi possivel abrir o ambiente da empresa " + cEmp + "/" + cFil + " para a geracao."
    EndIf

    Begin Sequence
        ZGerar(cParam, cExec, cUser, cOpc, cBolRecs, @aOk, @aLog)
    Recover
        aAdd(aLog, "ERRO durante a geracao: " + IIf(oErro <> Nil, AllTrim(oErro:Description), "motivo nao identificado") + ;
                   ". Os documentos podem estar incompletos (pilha do erro no console.log do servidor).")
        If oErro <> Nil
            ConOut("ZPAINFAT/ZPFJOB - erro na geracao: " + oErro:Description + CRLF + oErro:ErrorStack)
        EndIf
    End Sequence

    ErrorBlock(bErro)
    RpcClearEnv()

    aEval(aOk , {|x| cRet += "#OK#" + x + CRLF})
    aEval(aLog, {|x| cRet += x + CRLF})

Return cRet

//------------------------------------------------------------------
// Roda dentro da sessao do ZPFJOB (sem tela)
Static Function ZGerar(cParam, cExec, cUser, cOpc, cBolRecs, aOk, aLog)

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

    // Variaveis que o U_DANFEProc (danfeii.prw) espera encontrar. As perguntas
    // do grupo NFSIGW (MV_PAR01 a 08) sao preenchidas a cada nota no ZDanfeAdd.
    Private nConsNeg := 0.4
    Private nConsTex := 0.5
    Private oRetNF   := Nil
    Private MV_PAR01, MV_PAR02, MV_PAR03, MV_PAR04, MV_PAR05, MV_PAR06, MV_PAR07, MV_PAR08

    If !FindFunction("RetIdEnti")
        aAdd(aLog, "Funcao RetIdEnti nao encontrada no RPO. Verificar com a TI.")
        Return
    EndIf
    cIdEnt := RetIdEnti()

    // Um unico PDF com os DANFEs de todas as notas desta geracao
    If SubStr(cOpc, 2, 1) <> "S"
        // DANFE desligado (teste)
    ElseIf ExistBlock("DANFEProc")
        oDanfe := ZNovoPdf("DANFES_" + cStamp, cExec, 78, 60)
    Else
        aAdd(aLog, "U_DANFEProc nao encontrado no RPO - DANFEs nao gerados.")
    EndIf

    For nI := 1 To Len(aTok)
        If ZGeraCarga(Left(aTok[nI], nTamCod), SubStr(aTok[nI], nTamCod + 1), cExec, cIdEnt, cUrlTss, ;
                      @aLog, oDanfe, @nDanfes, cOpc)
            aAdd(aOk, aTok[nI])
        EndIf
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
// Objeto de impressao em PDF gravado no servidor, sem tela e sem visualizar.
// Usado para o PDF unico de DANFEs e para o PDF unico de boletos.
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
//  - Romaneio + conferencia: um PDF por carga
Static Function ZGeraCarga(cCarga, cSeq, cDir, cIdEnt, cUrlTss, aLog, oDanfe, nDanfes, cOpc)

    Local lXml   := SubStr(cOpc, 1, 1) == "S"
    Local lRoman := SubStr(cOpc, 4, 1) == "S"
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
        aAdd(aLog, cTxt + cValToChar(nPend) + " nota(s) ainda nao autorizada(s) - carga ignorada. Use 'Atualizar' e tente de novo.")
        Return .F.
    EndIf

    For nI := 1 To Len(aNotas)

        // XML (direto do TSS)
        If lXml .And. !ZGeraXml(aNotas[nI,1], aNotas[nI,2], aNotas[nI,5], cIdEnt, cUrlTss, cDir)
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

    // Romaneio + conferencia de carga (SIROMS02)
    If lRoman .And. !U_TSOMS03G(cCarga, cSeq, cDir, .T.)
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
// Acrescenta o DANFE (retrato) de uma nota ao PDF unico, usando o U_DANFEProc
// do danfeii.prw. O Print() e feito no ZGerar, depois da ultima nota.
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
    Local cNome   := ""
    Local cLista  := ""
    Local aCfg    := {ZP_BOL_BANCO, ZP_BOL_AGENCIA, ZP_BOL_CONTA, ZP_BOL_SUBCTA, ZP_BOL_CART, ;
                      ZP_BOL_LOGO, ZP_BOL_MULTA, ZP_BOL_JUROS, cUser}
    Local aArq    := {}
    Local nQtd    := 0

    If !ExistBlock("FXBOL002A")
        aAdd(aLog, "Boletos: U_FXBOL002A nao encontrado no RPO (compilar o FXBOL002.prw).")
        Return
    EndIf

    // Nome do arquivo com os numeros das notas sem zeros a esquerda. Muitas
    // notas estourariam o limite de caminho do Windows: nesse caso usa a
    // primeira e a ultima nota e a quantidade.
    aEval(aBolNFs, {|x| cLista += IIf(Empty(cLista), "", ", ") + x})
    If Len(cLista) > 150
        cLista := aBolNFs[1] + " a " + aTail(aBolNFs) + " (" + cValToChar(Len(aBolNFs)) + " notas)"
    EndIf
    cNome := "BOLETOS - NFs " + cLista + ".pdf"

    oBol := ZNovoPdf(cTmp, cDir, 72, 10)
    nQtd := U_FXBOL002A(oBol, aBolRecs, aCfg, @aLog)

    If ValType(nQtd) <> "N" .Or. nQtd == 0
        FreeObj(oBol)
        aAdd(aLog, "Boletos: nenhum boleto gerado.")
        Return
    EndIf

    oBol:Print()
    FreeObj(oBol)

    // O PDF sai com o nome temporario; renomeia para o nome final
    aArq := Directory(cDir + cTmp + "*.pdf")
    If Empty(aArq)
        aAdd(aLog, "Boletos: arquivo PDF nao encontrado apos a impressao.")
    ElseIf FRename(cDir + aArq[1,1], cDir + cNome) == 0
        aAdd(aLog, "Boletos: " + cValToChar(nQtd) + " boleto(s) em '" + cNome + "'.")
    Else
        aAdd(aLog, "Boletos: " + cValToChar(nQtd) + " boleto(s) gerados, mas nao foi possivel renomear o arquivo.")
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

Static Function ZMkDir(cDir)
    If !ExistDir(cDir)
        MakeDir(cDir)
    EndIf
Return

Static Function ZShowLog(aLog)

    Local cMsg := ""

    aEval(aLog, {|x| cMsg += x + CRLF})
    If !Empty(cMsg)
        MsgInfo(cMsg, "Resumo da geracao")
    EndIf

Return
