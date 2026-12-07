#Include "totvs.ch"

/*/{Protheus.doc} FXSELTST
Bateria de testes da integracao Sellentt. Fora do pacote de producao.
Executar em homologacao: U_FXSELTST.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELTST()

    Local aRes   := {} as Array
    Local cTexto := "" as Character
    Local nFalha := 0 as Numeric
    Local nI     := 0 as Numeric
    Local oDlg
    Local oMemo

    _TstApi(aRes)
    _TstCtl(aRes)
    _TstHash(aRes)
    _TstParc(aRes)

    If MsgYesNo("Executar tambem as chamadas REAIS a API Sellentt (usa o token do MV_FXSTOK)?", "FXSELTST")
        _TstApiReal(aRes)
    EndIf

    For nI := 1 To Len(aRes)
        cTexto += IIf(aRes[nI][1], "[OK]    ", "[FALHA] ") + aRes[nI][2] + ;
                  IIf(aRes[nI][1], "", " -> " + aRes[nI][3]) + CRLF
        If !aRes[nI][1]
            nFalha++
        EndIf
    Next nI

    cTexto := cValToChar(Len(aRes) - nFalha) + " ok, " + cValToChar(nFalha) + " falha(s)" + CRLF + CRLF + cTexto
    ConOut(cTexto)

    DEFINE MSDIALOG oDlg TITLE "FXSELTST" FROM 0,0 TO 460,700 PIXEL
    @ 005,005 GET oMemo VAR cTexto MEMO SIZE 340,200 OF oDlg PIXEL
    DEFINE SBUTTON FROM 210,315 TYPE 1 ACTION oDlg:End() ENABLE OF oDlg PIXEL
    ACTIVATE MSDIALOG oDlg CENTERED

Return

/*/{Protheus.doc} _Ok
Registra uma verificacao.
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@param cNome, character, nome do teste
@param xEsp, variant, valor esperado
@param xObt, variant, valor obtido
@return Nil
/*/
Static Function _Ok(aRes, cNome, xEsp, xObt)

    Local lOk := .F. as Logical

    lOk := ValType(xEsp) == ValType(xObt) .And. xEsp == xObt
    aAdd(aRes, {lOk, cNome, "esperado [" + cValToChar(xEsp) + "] obtido [" + cValToChar(xObt) + "]"})

Return

/*/{Protheus.doc} _TstApi
Testes do FxSelApi que nao chamam a rede (7 verificacoes). Os valores esperados
de host, base e path saem dos parametros MV_FXSURL, MV_FXSVER e MV_FXSV01, do
mesmo jeito que a classe documenta, e nao de valores fixos.
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@return Nil
/*/
Static Function _TstApi(aRes)

    Local oApi     := FxSelApi():New("M")
    Local jErro    := JsonObject():New()
    Local jRes     := Nil
    Local cMsg     := "" as Character
    Local cUrlEsp  := "" as Character
    Local cRestEsp := "" as Character
    Local cHostEsp := "" as Character
    Local cBaseEsp := "" as Character
    Local cVerEsp  := "" as Character
    Local cPathEsp := "" as Character
    Local nEsp     := 0 as Numeric
    Local nPosEsp  := 0 as Numeric

    // Esperado calculado como a classe: sem "/" final; host = esquema + dominio;
    // base = resto do caminho; versao = MV_FXSV01 ou, se vazia, MV_FXSVER.
    cUrlEsp := AllTrim(SuperGetMV("MV_FXSURL", .F., "https://api.sellentt.com.br/api"))
    If Right(cUrlEsp, 1) == "/"
        cUrlEsp := Left(cUrlEsp, Len(cUrlEsp) - 1)
    EndIf
    nEsp     := At("://", cUrlEsp)
    cRestEsp := SubStr(cUrlEsp, nEsp + 3)
    nPosEsp  := At("/", cRestEsp)
    If nPosEsp > 0
        cHostEsp := Left(cUrlEsp, nEsp + 2) + Left(cRestEsp, nPosEsp - 1)
        cBaseEsp := SubStr(cRestEsp, nPosEsp)
    Else
        cHostEsp := cUrlEsp
        cBaseEsp := ""
    EndIf
    cVerEsp := AllTrim(SuperGetMV("MV_FXSV01", .F., ""))
    If Empty(cVerEsp)
        cVerEsp := AllTrim(SuperGetMV("MV_FXSVER", .F., "v1"))
    EndIf
    cPathEsp := cBaseEsp + "/" + cVerEsp + "/payment_term"

    _Ok(aRes, "API host vem da MV_FXSURL", cHostEsp, oApi:cHost)
    _Ok(aRes, "API base vem da MV_FXSURL", cBaseEsp, oApi:cBase)
    _Ok(aRes, "API path do endpoint 1"   , cPathEsp, oApi:path(1, "payment_term"))

    jErro:FromJson('{"error":"Unprocessable Entity","invalid_fields":{"term":"obrigatorio"}}')
    cMsg := oApi:msgErro(422, jErro)
    _Ok(aRes, "API msgErro traz o HTTP"          , .T., "HTTP 422" $ cMsg)
    _Ok(aRes, "API msgErro traz invalid_fields"  , .T., "term: obrigatorio" $ cMsg)
    _Ok(aRes, "API msgErro sem corpo"            , "HTTP 500", oApi:msgErro(500, Nil))

    // Token vazio: execHttp sai antes do FWRest, sem rede. Grava 1 linha na ZS2 (HTTP 401).
    oApi:cToken := ""
    jRes := oApi:get(oApi:path(1, "payment_term"), "page=1&limit=5", "TESTE", "")
    _Ok(aRes, "API sem token devolve ok falso", .F., jRes["ok"])

Return

/*/{Protheus.doc} _TstApiReal
Chamadas reais: GET de lista com o token certo (200) e com token invalido (401).
As duas chamadas ficam registradas na ZS2 (conferir no monitor).
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@return Nil
/*/
Static Function _TstApiReal(aRes)

    Local oApi := FxSelApi():New("M")
    Local jRes := Nil

    jRes := oApi:get(oApi:path(1, "payment_term"), "page=1&limit=5", "TESTE", "")
    _Ok(aRes, "REAL GET payment_term HTTP 200", 200, jRes["http"])
    _Ok(aRes, "REAL GET payment_term ok"      , .T., jRes["ok"])
    _Ok(aRes, "REAL GET payment_term tem data", .T., ValType(jRes["body"]) == "J" .And. ValType(jRes["body"]["data"]) == "A")

    oApi:cToken := "token-invalido-de-teste"
    jRes := oApi:get(oApi:path(1, "payment_term"), "page=1&limit=5", "TESTE", "")
    _Ok(aRes, "REAL token invalido HTTP 401", 401, jRes["http"])

Return

/*/{Protheus.doc} _TstCtl
Testes do FxSelCtl na entidade TESTE (gravados e apagados na ZS1).
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@return Nil
/*/
Static Function _TstCtl(aRes)

    Local oCtl    := FxSelCtl():New("TESTE")
    Local aAtivos := {} as Array

    oCtl:exclui("K1")
    _Ok(aRes, "CTL chave inexistente"      , .F., oCtl:seekChave("K1"))

    oCtl:vincula("K1", "C1", "99")
    _Ok(aRes, "CTL vincula grava chave"    , .T., oCtl:seekChave("K1"))
    _Ok(aRes, "CTL vincula grava id"       , "99", AllTrim(ZS1->ZS1_IDSEL))
    _Ok(aRes, "CTL vincula hash vazio"     , "", AllTrim(ZS1->ZS1_HASH))
    _Ok(aRes, "CTL seekId"                 , .T., oCtl:seekId("99"))
    _Ok(aRes, "CTL seekCode"               , .T., oCtl:seekCode("C1"))
    _Ok(aRes, "CTL existeAlgum"            , .T., oCtl:existeAlgum())

    oCtl:gravaOk("K1", "C1", "", "HASH1")
    oCtl:seekChave("K1")
    _Ok(aRes, "CTL gravaOk status 1"       , "1", ZS1->ZS1_STATUS)
    _Ok(aRes, "CTL gravaOk mantem id"      , "99", AllTrim(ZS1->ZS1_IDSEL))
    _Ok(aRes, "CTL gravaOk hash"           , "HASH1", AllTrim(ZS1->ZS1_HASH))

    oCtl:gravaErro("K1", "C1", "erro de teste")
    oCtl:seekChave("K1")
    _Ok(aRes, "CTL gravaErro status 2"     , "2", ZS1->ZS1_STATUS)
    _Ok(aRes, "CTL gravaErro mantem hash"  , "HASH1", AllTrim(ZS1->ZS1_HASH))
    _Ok(aRes, "CTL gravaErro mensagem"     , "erro de teste", AllTrim(ZS1->ZS1_ULTMSG))

    oCtl:zeraHash("K1")
    oCtl:seekChave("K1")
    _Ok(aRes, "CTL zeraHash"               , "", AllTrim(ZS1->ZS1_HASH))

    aAtivos := oCtl:listaAtivos()
    _Ok(aRes, "CTL listaAtivos com K1"     , 1, Len(aAtivos))

    oCtl:gravaInativo("K1")
    oCtl:seekChave("K1")
    _Ok(aRes, "CTL gravaInativo status 3"  , "3", ZS1->ZS1_STATUS)
    _Ok(aRes, "CTL listaAtivos sem K1"     , 0, Len(oCtl:listaAtivos()))

    oCtl:exclui("K1")
    _Ok(aRes, "CTL exclui"                 , .F., oCtl:seekChave("K1"))

Return

/*/{Protheus.doc} _TstHash
O hash nao depende da ordem de insercao das chaves e muda quando um valor muda.
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@return Nil
/*/
Static Function _TstHash(aRes)

    Local oSync := FxSelPrazo():New("M")
    Local jA    := JsonObject():New()
    Local jB    := JsonObject():New()
    Local cHA   := "" as Character

    jA["code"] := "001"
    jA["day"]  := 30
    jB["day"]  := 30
    jB["code"] := "001"

    cHA := oSync:hashJson(jA)
    _Ok(aRes, "HASH tem 32 caracteres"        , 32, Len(cHA))
    _Ok(aRes, "HASH independe da ordem"       , cHA, oSync:hashJson(jB))

    jB["day"] := 31
    _Ok(aRes, "HASH muda com o valor"         , .F., cHA == oSync:hashJson(jB))

Return

/*/{Protheus.doc} _TstParc
Calculo de term/day/installments/demand_entry a partir das parcelas.
@type Static Function
@author Lucas
@since 30/11/2026
@param aRes, array, resultados
@return Nil
/*/
Static Function _TstParc(aRes)

    Local oPrz  := FxSelPrazo():New("M")
    Local dBase := SToD("20261201") as Date
    Local jP    := Nil

    jP := oPrz:calcParcelas({{dBase + 28, 500}, {dBase + 56, 500}}, dBase)
    _Ok(aRes, "PARC 28/56 term"        , "28/56", jP["term"])
    _Ok(aRes, "PARC 28/56 day"         , 42, jP["day"])
    _Ok(aRes, "PARC 28/56 installments", 2, jP["installments"])
    _Ok(aRes, "PARC 28/56 sem entrada" , 0, jP["demand_entry"])

    jP := oPrz:calcParcelas({{dBase, 300}, {dBase + 30, 700}}, dBase)
    _Ok(aRes, "PARC 0/30 term"         , "0/30", jP["term"])
    _Ok(aRes, "PARC 0/30 day"          , 15, jP["day"])
    _Ok(aRes, "PARC 0/30 com entrada"  , 1, jP["demand_entry"])

    jP := oPrz:calcParcelas({{dBase + 28, 500}, {dBase + 35, 500}}, dBase)
    _Ok(aRes, "PARC media arredonda"   , 32, jP["day"])

    jP := oPrz:calcParcelas({{dBase + 30, 1000}}, dBase)
    _Ok(aRes, "PARC 30 term"           , "30", jP["term"])
    _Ok(aRes, "PARC 30 installments"   , 1, jP["installments"])

    // Tipos 3 e 4: prazo nominal do E4_COND (casos reais da SAFRA)
    jP := oPrz:calcParcelas(_Venc(oPrz:diasNominais("3", "1,28,12,13,14,15,17,18,19,20,21,22,23,24"), dBase), dBase)
    _Ok(aRes, "NOMINAL 034 term"        , "28", jP["term"])
    _Ok(aRes, "NOMINAL 034 installments", 1, jP["installments"])

    jP := oPrz:calcParcelas(_Venc(oPrz:diasNominais("3", "4,28,1,2,3,11,13,15,17,19,21,23,25,26,27"), dBase), dBase)
    _Ok(aRes, "NOMINAL 052 term"        , "28/58/88/118", jP["term"])
    _Ok(aRes, "NOMINAL 052 day"         , 73, jP["day"])

    jP := oPrz:calcParcelas(_Venc(oPrz:diasNominais("3", "12,10,10"), dBase), dBase)
    _Ok(aRes, "NOMINAL 101 term"        , "10/40/70/100/130/160/190/220/250/280/310/340", jP["term"])
    _Ok(aRes, "NOMINAL 101 installments", 12, jP["installments"])

    jP := oPrz:calcParcelas(_Venc(oPrz:diasNominais("4", "1,45,4"), dBase), dBase)
    _Ok(aRes, "NOMINAL 040 tipo 4 term" , "45", jP["term"])

    _Ok(aRes, "NOMINAL E4_COND invalido", 0, Len(oPrz:diasNominais("3", "X")))

Return

/*/{Protheus.doc} _Venc
Converte dias em parcelas {{data, valor}} para usar no calcParcelas.
@type Static Function
@author Lucas
@since 01/12/2026
@param aDias, array, dias de cada parcela
@param dBase, date, data base
@return Array, {{dBase + dias, 0}, ...}
/*/
Static Function _Venc(aDias, dBase)

    Local aRet := {} as Array
    Local nI   := 0 as Numeric

    For nI := 1 To Len(aDias)
        aAdd(aRet, {dBase + aDias[nI], 0})
    Next nI

Return aRet
