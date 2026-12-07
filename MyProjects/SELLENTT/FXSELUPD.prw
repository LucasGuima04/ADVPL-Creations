#Include "totvs.ch"

/*/{Protheus.doc} FXSELUPD
Compatibilizador da integracao Sellentt (SAFRA).

Cria ou atualiza as tabelas ZS1 (vinculo Protheus x Sellentt) e ZS2 (log das
chamadas a API) - SX2, SX3, SIX e estrutura fisica - e os parametros MV_FXS*
no SX6. Pode ser executado de novo sem problema: o que ja existe e pulado, campo novo
e acrescentado, parametro existente NUNCA tem o conteudo sobrescrito.

Rodar pelo menu, com o sistema livre, antes de qualquer outra rotina FXSEL*.
Rodar UMA VEZ POR EMPRESA (grupo): o SX2 e criado apenas para a empresa logada (cEmpAnt).

@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELUPD()

    Local aTabs   := {} as Array
    Local aParams := {} as Array
    Local aLog    := {} as Array
    Local nI      := 0 as Numeric

    If !MsgYesNo("Este compatibilizador cria/atualiza as tabelas ZS1 e ZS2 e " + ;
                 "os parametros MV_FXS* da integracao Sellentt." + CRLF + CRLF + ;
                 "Rode uma vez para cada empresa (o SX2 e criado so para a empresa logada)." + CRLF + ;
                 "Execute com o sistema livre (ninguem usando ZS1/ZS2). Continuar?", ;
                 "FXSELUPD")
        Return
    EndIf

    aTabs   := _UpdTabs()
    aParams := _UpdParams()

    For nI := 1 To Len(aTabs)
        _UpdTabela(aTabs[nI], aLog)
    Next nI

    For nI := 1 To Len(aParams)
        _UpdParam(aParams[nI], aLog)
    Next nI

    _UpdResumo(aLog)

Return

/*/{Protheus.doc} _UpdTabs
Definicao das tabelas.
  [1] alias  [2] descricao
  [3] campos {nome, tipo, tamanho, decimais, titulo, descricao, cbox}
  [4] indices {chave, descricao}, na ordem 1, 2, 3...
@type Static Function
@author Lucas
@since 30/11/2026
@return Array, tabelas
/*/
Static Function _UpdTabs()

    Local aTabs := {} as Array
    Local aZS1  := {} as Array
    Local aZS2  := {} as Array
    Local nFil  := FWSizeFilial() as Numeric

    aAdd(aZS1, {"ZS1_FILIAL", "C", nFil, 0, "Filial"      , "Filial"                    , ""})
    aAdd(aZS1, {"ZS1_ENTIDA", "C",   20, 0, "Entidade"    , "Entidade da integracao"    , ""})
    aAdd(aZS1, {"ZS1_CHAVE" , "C",   60, 0, "Chave"       , "Chave no Protheus"         , ""})
    aAdd(aZS1, {"ZS1_CODSEL", "C",   30, 0, "Cod.Sellentt", "Code enviado a Sellentt"   , ""})
    aAdd(aZS1, {"ZS1_IDSEL" , "C",   40, 0, "Id Sellentt" , "Id registro Sellentt", ""})
    aAdd(aZS1, {"ZS1_HASH"  , "C",   32, 0, "Hash"        , "MD5 do ultimo envio ok"    , ""})
    aAdd(aZS1, {"ZS1_STATUS", "C",    1, 0, "Status"      , "Situacao do vinculo"       , ;
                "1=Sincronizado;2=Erro;3=Inativado"})
    aAdd(aZS1, {"ZS1_DTSINC", "D",    8, 0, "Dt.Sinc"     , "Data do ultimo envio ok"   , ""})
    aAdd(aZS1, {"ZS1_HRSINC", "C",    8, 0, "Hr.Sinc"     , "Hora do ultimo envio ok"   , ""})
    aAdd(aZS1, {"ZS1_ULTMSG", "C",  250, 0, "Ult.Msg"     , "Ultima mensagem de erro"   , ""})

    aAdd(aTabs, {"ZS1", "Vinculo Protheus x Sellentt", aZS1, ;
                 {{"ZS1_FILIAL+ZS1_ENTIDA+ZS1_CHAVE" , "Entidade + Chave"}, ;
                  {"ZS1_FILIAL+ZS1_ENTIDA+ZS1_IDSEL" , "Entidade + Id Sellentt"}, ;
                  {"ZS1_FILIAL+ZS1_ENTIDA+ZS1_CODSEL", "Entidade + Code"}}})

    aAdd(aZS2, {"ZS2_FILIAL", "C", nFil, 0, "Filial"  , "Filial"                    , ""})
    aAdd(aZS2, {"ZS2_DATA"  , "D",    8, 0, "Data"    , "Data da chamada"           , ""})
    aAdd(aZS2, {"ZS2_HORA"  , "C",    8, 0, "Hora"    , "Hora da chamada"           , ""})
    aAdd(aZS2, {"ZS2_ENTIDA", "C",   20, 0, "Entidade", "Entidade da integracao"    , ""})
    aAdd(aZS2, {"ZS2_CHAVE" , "C",   60, 0, "Chave"   , "Chave no Protheus"         , ""})
    aAdd(aZS2, {"ZS2_METODO", "C",    6, 0, "Metodo"  , "GET POST PUT DELETE VALID" , ""})
    aAdd(aZS2, {"ZS2_URL"   , "C",  250, 0, "URL"     , "Caminho chamado"           , ""})
    aAdd(aZS2, {"ZS2_HTTP"  , "N",    3, 0, "HTTP"    , "Status HTTP (0=sem resp.)" , ""})
    aAdd(aZS2, {"ZS2_STATUS", "C",    1, 0, "Status"  , "Resultado da chamada"      , "1=OK;2=Erro"})
    aAdd(aZS2, {"ZS2_MSG"   , "C",  250, 0, "Mensagem", "Mensagem resumida"         , ""})
    aAdd(aZS2, {"ZS2_ENVIO" , "M",   10, 0, "Enviado" , "JSON enviado"              , ""})
    aAdd(aZS2, {"ZS2_RETORN", "M",   10, 0, "Recebido", "JSON recebido"             , ""})
    aAdd(aZS2, {"ZS2_ORIGEM", "C",    1, 0, "Origem"  , "J=Job M=Manual"            , "J=Job;M=Manual"})
    aAdd(aZS2, {"ZS2_USER"  , "C",   25, 0, "Usuario" , "Usuario da chamada"        , ""})

    aAdd(aTabs, {"ZS2", "Log das chamadas a API Sellentt", aZS2, ;
                 {{"ZS2_FILIAL+DTOS(ZS2_DATA)+ZS2_HORA"           , "Data + Hora"}, ;
                  {"ZS2_FILIAL+ZS2_ENTIDA+ZS2_CHAVE+DTOS(ZS2_DATA)", "Entidade + Chave + Data"}}})

Return aTabs

/*/{Protheus.doc} _UpdParams
Definicao dos parametros: {nome, tipo, descricao, conteudo inicial}.
@type Static Function
@author Lucas
@since 30/11/2026
@return Array, parametros
/*/
Static Function _UpdParams()

    Local aPar := {} as Array

    aAdd(aPar, {"MV_FXSURL", "C", "URL base da API Sellentt"             , "https://api.sellentt.com.br/api"})
    aAdd(aPar, {"MV_FXSTOK", "C", "Token Bearer da API Sellentt"         , ""})
    aAdd(aPar, {"MV_FXSTO2", "C", "Token Sellentt (continuacao)"         , ""})
    aAdd(aPar, {"MV_FXSVER", "C", "Versao padrao da API Sellentt (v1/v2)", "v1"})
    aAdd(aPar, {"MV_FXSTMO", "N", "Timeout HTTP Sellentt em segundos"    , "60"})

Return aPar

/*/{Protheus.doc} _UpdTabela
Cria o que falta de uma tabela (SX2, SX3, SIX) e atualiza o fisico.
@type Static Function
@author Lucas
@since 30/11/2026
@param aTab, array, item de _UpdTabs
@param aLog, array, linhas do resumo (por referencia de array)
@return Nil
/*/
Static Function _UpdTabela(aTab, aLog)

    Local aArea  := GetArea() as Array
    Local aCpos  := aTab[3] as Array
    Local aInd   := aTab[4] as Array
    Local cAlias := aTab[1] as Character
    Local lMexeu := .F. as Logical
    Local nI     := 0 as Numeric

    DbSelectArea("SX2")
    SX2->(DbSetOrder(1))

    If !SX2->(DbSeek(cAlias))
        RecLock("SX2", .T.)
            SX2->X2_CHAVE   := cAlias
            SX2->X2_PATH    := ""
            SX2->X2_ARQUIVO := cAlias + cEmpAnt + "0"
            SX2->X2_NOME    := aTab[2]
            SX2->X2_NOMESPA := aTab[2]
            SX2->X2_NOMEENG := aTab[2]
            SX2->X2_MODO    := "C"
            SX2->X2_MODOUN  := "C"
            SX2->X2_MODOEMP := "C"
            SX2->X2_DELET   := 0
        SX2->(MsUnlock())
        aAdd(aLog, cAlias + ": tabela criada no SX2")
        lMexeu := .T.
    EndIf

    For nI := 1 To Len(aCpos)
        If _UpdTemCpo(aCpos[nI][1])
            If !_UpdCpoFis(cAlias, aCpos[nI][1])
                lMexeu := .T.
            EndIf
            Loop
        EndIf
        If !_UpdCpo(cAlias, aCpos[nI])
            aAdd(aLog, "ERRO: campo modelo A6_COD nao encontrado, campo " + aCpos[nI][1] + " nao criado")
            Loop
        EndIf
        aAdd(aLog, cAlias + ": campo " + aCpos[nI][1] + " criado no SX3")
        lMexeu := .T.
    Next nI

    For nI := 1 To Len(aInd)
        If _UpdIndice(cAlias, cValToChar(nI), aInd[nI][1], aInd[nI][2])
            aAdd(aLog, cAlias + ": indice " + cValToChar(nI) + " criado no SIX")
            lMexeu := .T.
        EndIf
    Next nI

    If lMexeu
        _UpdX31(cAlias, aLog)
    Else
        aAdd(aLog, cAlias + ": sem alteracoes")
    EndIf

    RestArea(aArea)

Return

/*/{Protheus.doc} _UpdTemCpo
Diz se o campo existe no SX3.
@type Static Function
@author Lucas
@since 30/11/2026
@param cCampo, character, nome do campo
@return Logical, .T. se existe
/*/
Static Function _UpdTemCpo(cCampo)

    Local aArea := GetArea() as Array
    Local lTem  := .F. as Logical

    DbSelectArea("SX3")
    SX3->(DbSetOrder(2))
    lTem := SX3->(DbSeek(PadR(cCampo, Len(SX3->X3_CAMPO))))

    RestArea(aArea)

Return lTem

/*/{Protheus.doc} _UpdCpoFis
Diz se a coluna existe na tabela do banco. O SX3 nao basta: a X31UpdTable de
uma execucao anterior pode ter falhado com a tabela em uso.
@type Static Function
@author Lucas
@since 30/11/2026
@param cAlias, character, tabela
@param cCampo, character, campo
@return Logical, .T. quando a coluna existe no banco
/*/
Static Function _UpdCpoFis(cAlias, cCampo)

    Local aArea  := GetArea() as Array
    Local cQry   := GetNextAlias() as Character
    Local cQuery := "" as Character
    Local lTem   := .F. as Logical
    Local bErro

    // Probe valido tambem para coluna memo (MAX nao serve)
    cQuery := "SELECT " + AllTrim(cCampo) + " FROM " + RetSqlName(cAlias) + " WHERE 1=0"
    bErro  := ErrorBlock({|oErr| Break(oErr)})

    BEGIN SEQUENCE
        DBUseArea(.T., "TOPCONN", TCGenQry(,, cQuery), cQry, .F., .T.)
        (cQry)->(DBCloseArea())
        lTem := .T.
    RECOVER
        lTem := .F.
    END SEQUENCE

    ErrorBlock(bErro)
    RestArea(aArea)

Return lTem

/*/{Protheus.doc} _UpdCpo
Grava um campo de tabela nova no SX3 copiando os campos codificados
(X3_USADO, X3_RESERV...) do campo modelo A6_COD, como no FXPB001.
@type Static Function
@author Lucas
@since 30/11/2026
@param cAlias, character, tabela
@param aCampo, array, {nome, tipo, tamanho, decimais, titulo, descricao, cbox}
@return Logical, .T. quando criou; .F. quando o campo modelo A6_COD nao existe no SX3 (nada gravado)
/*/
Static Function _UpdCpo(cAlias, aCampo)

    Local aArea  := GetArea() as Array
    Local aReg   := {} as Array
    Local cOrdem := _UpdOrdem(cAlias) as Character
    Local nI     := 0 as Numeric
    Local nPos   := 0 as Numeric

    DbSelectArea("SX3")
    SX3->(DbSetOrder(2))

    If !SX3->(DbSeek(PadR("A6_COD", Len(SX3->X3_CAMPO))))
        RestArea(aArea)
        Return .F.
    EndIf

    For nI := 1 To SX3->(FCount())
        aAdd(aReg, {SX3->(FieldName(nI)), SX3->(FieldGet(nI))})
    Next nI

    RecLock("SX3", .T.)
        For nI := 1 To Len(aReg)
            nPos := SX3->(FieldPos(aReg[nI][1]))
            If nPos > 0
                SX3->(FieldPut(nPos, aReg[nI][2]))
            EndIf
        Next nI
        SX3->X3_ARQUIVO := cAlias
        SX3->X3_ORDEM   := cOrdem
        SX3->X3_CAMPO   := PadR(aCampo[1], Len(SX3->X3_CAMPO))
        SX3->X3_TIPO    := aCampo[2]
        SX3->X3_TAMANHO := aCampo[3]
        SX3->X3_DECIMAL := aCampo[4]
        SX3->X3_TITULO  := Left(aCampo[5], Len(SX3->X3_TITULO))
        SX3->X3_TITSPA  := Left(aCampo[5], Len(SX3->X3_TITSPA))
        SX3->X3_TITENG  := Left(aCampo[5], Len(SX3->X3_TITENG))
        SX3->X3_DESCRIC := Left(aCampo[6], Len(SX3->X3_DESCRIC))
        SX3->X3_DESCSPA := Left(aCampo[6], Len(SX3->X3_DESCSPA))
        SX3->X3_DESCENG := Left(aCampo[6], Len(SX3->X3_DESCENG))
        SX3->X3_PROPRI  := "U"
        SX3->X3_VISUAL  := "A"
        SX3->X3_BROWSE  := IIf(aCampo[2] == "M", "N", "S")
        SX3->X3_OBRIGAT := "N"
        SX3->X3_CONTEXT := "R"
        SX3->X3_RESERV  := ""
        SX3->X3_PICTURE := ""
        SX3->X3_PICTVAR := ""
        SX3->X3_VALID   := ""
        SX3->X3_VLDUSER := ""
        SX3->X3_RELACAO := ""
        SX3->X3_F3      := ""
        SX3->X3_TRIGGER := ""
        SX3->X3_WHEN    := ""
        SX3->X3_INIBRW  := ""
        SX3->X3_CHECK   := ""
        SX3->X3_CBOX    := aCampo[7]
        SX3->X3_CBOXSPA := aCampo[7]
        SX3->X3_CBOXENG := aCampo[7]
        SX3->X3_GRPSXG  := ""
        SX3->X3_FOLDER  := ""
    SX3->(MsUnlock())

    RestArea(aArea)

Return .T.

/*/{Protheus.doc} _UpdOrdem
Proxima ordem livre de campo da tabela no SX3.
@type Static Function
@author Lucas
@since 30/11/2026
@param cAlias, character, tabela
@return Character, ordem
/*/
Static Function _UpdOrdem(cAlias)

    Local aArea   := GetArea() as Array
    Local cUltima := "" as Character

    DbSelectArea("SX3")
    SX3->(DbSetOrder(1))

    If SX3->(DbSeek(cAlias))
        While !SX3->(Eof()) .And. AllTrim(SX3->X3_ARQUIVO) == cAlias
            cUltima := SX3->X3_ORDEM
            SX3->(DbSkip())
        EndDo
    EndIf

    RestArea(aArea)

    If Empty(cUltima)
        Return "01"
    EndIf

Return Soma1(cUltima)

/*/{Protheus.doc} _UpdIndice
Grava um indice no SIX quando ainda nao existe.
@type Static Function
@author Lucas
@since 30/11/2026
@param cAlias, character, tabela
@param cOrdem, character, ordem ("1", "2"...)
@param cChave, character, expressao da chave
@param cDescr, character, descricao
@return Logical, .T. quando criou
/*/
Static Function _UpdIndice(cAlias, cOrdem, cChave, cDescr)

    Local aArea := GetArea() as Array

    DbSelectArea("SIX")
    SIX->(DbSetOrder(1))

    If SIX->(DbSeek(cAlias + cOrdem))
        RestArea(aArea)
        Return .F.
    EndIf

    RecLock("SIX", .T.)
        SIX->INDICE    := cAlias
        SIX->ORDEM     := cOrdem
        SIX->CHAVE     := cChave
        SIX->DESCRICAO := cDescr
        SIX->DESCSPA   := cDescr
        SIX->DESCENG   := cDescr
        SIX->PROPRI    := "U"
        SIX->SHOWPESQ  := "S"
    SIX->(MsUnlock())

    RestArea(aArea)

Return .T.

/*/{Protheus.doc} _UpdX31
Leva a estrutura fisica ao que esta no dicionario (X31UpdTable exige a tabela
livre). Sem a funcao no RPO, orienta o "Atualizar Dicionario" do SIGACFG.
@type Static Function
@author Lucas
@since 30/11/2026
@param cAlias, character, tabela
@param aLog, array, linhas do resumo
@return Nil
/*/
Static Function _UpdX31(cAlias, aLog)

    If !FindFunction("X31UpdTable")
        aAdd(aLog, cAlias + ": X31UpdTable indisponivel - rode 'Atualizar Dicionario' no SIGACFG")
        Return
    EndIf

    If Select(cAlias) > 0
        DbSelectArea(cAlias)
        DbCloseArea()
    EndIf

    __SetX31Mode(.F.)
    X31UpdTable(cAlias)

    If __GetX31Error()
        aAdd(aLog, cAlias + ": ERRO ao atualizar o fisico - " + __GetX31Trace())
        FWLogMsg("ERROR", , "FXSELUPD", "_UpdX31", , "99", "X31UpdTable falhou em " + cAlias, 0, 0, {})
    Else
        aAdd(aLog, cAlias + ": estrutura fisica atualizada")
    EndIf

Return

/*/{Protheus.doc} _UpdParam
Cria o parametro no SX6 quando nao existe. Existente nao e alterado.
@type Static Function
@author Lucas
@since 30/11/2026
@param aPar, array, {nome, tipo, descricao, conteudo}
@param aLog, array, linhas do resumo
@return Nil
/*/
Static Function _UpdParam(aPar, aLog)

    Local aArea  := GetArea() as Array
    Local cChave := "" as Character

    DbSelectArea("SX6")
    SX6->(DbSetOrder(1))
    cChave := PadR(aPar[1], Len(SX6->X6_VAR))

    If SX6->(DbSeek(xFilial("SX6") + cChave))
        aAdd(aLog, aPar[1] + ": ja existe (conteudo mantido)")
        RestArea(aArea)
        Return
    EndIf

    RecLock("SX6", .T.)
        SX6->X6_FIL     := xFilial("SX6")
        SX6->X6_VAR     := cChave
        SX6->X6_TIPO    := aPar[2]
        SX6->X6_DESCRIC := Left(aPar[3], Len(SX6->X6_DESCRIC))
        SX6->X6_DSCSPA  := Left(aPar[3], Len(SX6->X6_DSCSPA))
        SX6->X6_DSCENG  := Left(aPar[3], Len(SX6->X6_DSCENG))
        SX6->X6_CONTEUD := aPar[4]
        SX6->X6_CONTSPA := aPar[4]
        SX6->X6_CONTENG := aPar[4]
        SX6->X6_PROPRI  := "U"
    SX6->(MsUnlock())

    aAdd(aLog, aPar[1] + ": criado")
    RestArea(aArea)

Return

/*/{Protheus.doc} _UpdResumo
Mostra o resumo da execucao.
@type Static Function
@author Lucas
@since 30/11/2026
@param aLog, array, linhas
@return Nil
/*/
Static Function _UpdResumo(aLog)

    Local cTexto := "" as Character
    Local nI     := 0 as Numeric
    Local oDlg
    Local oMemo

    For nI := 1 To Len(aLog)
        cTexto += aLog[nI] + CRLF
    Next nI

    FWLogMsg("INFO", , "FXSELUPD", "FXSELUPD", , "01", cTexto, 0, 0, {})

    DEFINE MSDIALOG oDlg TITLE "FXSELUPD - Resumo" FROM 0,0 TO 420,620 PIXEL
    @ 005,005 GET oMemo VAR cTexto MEMO SIZE 300,180 OF oDlg PIXEL
    DEFINE SBUTTON FROM 190,275 TYPE 1 ACTION oDlg:End() ENABLE OF oDlg PIXEL
    ACTIVATE MSDIALOG oDlg CENTERED

Return
