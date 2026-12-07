#Include "totvs.ch"
#Include "fwmvcdef.ch"

/*/{Protheus.doc} FXSELMON
Monitor da integracao Sellentt: log das chamadas (ZS2), com visualizacao do
JSON enviado/recebido, sincronizacao manual e reprocessamento.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELMON()

    Local aArea := GetArea()

    Private oBrowse   := Nil
    Private aRotina   := MenuDef()
    Private cCadastro := "Monitor da integracao Sellentt"

    If !FwAliasInDic("ZS2")
        MsgStop("A tabela ZS2 nao existe no dicionario. Execute o compatibilizador FXSELUPD.", "FXSELMON")
    Else
        oBrowse := FWMBrowse():New()
        oBrowse:SetAlias("ZS2")
        oBrowse:SetMenuDef("FXSELMON")
        oBrowse:SetDescription(cCadastro)
        oBrowse:AddLegend("ZS2_STATUS == '1'", "BR_VERDE"   , "OK")
        oBrowse:AddLegend("ZS2_STATUS == '2'", "BR_VERMELHO", "Erro")
        oBrowse:DisableReport()
        oBrowse:Activate()
    EndIf

    RestArea(aArea)

Return

/*/{Protheus.doc} MenuDef
@type Static Function
@author Lucas
@since 30/11/2026
@return Array, aRotina
/*/
Static Function MenuDef()

    Local aRot := {}

    ADD OPTION aRot TITLE "Visualizar JSON"    ACTION "U_FXSELVIS()" OPERATION 2 ACCESS 0
    ADD OPTION aRot TITLE "Sincronizar agora"  ACTION "U_FXSELSNM()" OPERATION 8 ACCESS 0
    ADD OPTION aRot TITLE "Reprocessar"        ACTION "U_FXSELREP()" OPERATION 8 ACCESS 0
    ADD OPTION aRot TITLE "Legenda"            ACTION "U_FXSELLEG()" OPERATION 8 ACCESS 0

Return aRot

/*/{Protheus.doc} FXSELVIS
Mostra a chamada posicionada com o JSON enviado e o recebido.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELVIS()

    Local cCab     := "" as Character
    Local cMsg     := "" as Character
    Local cEnvio   := ZS2->ZS2_ENVIO as Character
    Local cRetorno := ZS2->ZS2_RETORN as Character
    Local oDlg
    Local oEnv
    Local oRet

    cCab := DToC(ZS2->ZS2_DATA) + " " + ZS2->ZS2_HORA + "   " + AllTrim(ZS2->ZS2_METODO) + " " + ;
            AllTrim(ZS2->ZS2_URL) + "   HTTP " + cValToChar(ZS2->ZS2_HTTP) + ;
            "   " + AllTrim(ZS2->ZS2_ENTIDA) + " " + AllTrim(ZS2->ZS2_CHAVE)
    cMsg := "Mensagem: " + AllTrim(ZS2->ZS2_MSG)

    DEFINE MSDIALOG oDlg TITLE "Chamada a API Sellentt" FROM 0,0 TO 560,900 PIXEL
    @ 005,005 SAY cCab SIZE 440,10 OF oDlg PIXEL
    @ 016,005 SAY cMsg SIZE 440,10 OF oDlg PIXEL
    @ 029,005 SAY "Enviado" SIZE 100,10 OF oDlg PIXEL
    @ 038,005 GET oEnv VAR cEnvio MEMO SIZE 440,100 OF oDlg PIXEL
    @ 143,005 SAY "Recebido" SIZE 100,10 OF oDlg PIXEL
    @ 152,005 GET oRet VAR cRetorno MEMO SIZE 440,100 OF oDlg PIXEL
    DEFINE SBUTTON FROM 260,415 TYPE 1 ACTION oDlg:End() ENABLE OF oDlg PIXEL
    ACTIVATE MSDIALOG oDlg CENTERED

Return

/*/{Protheus.doc} FXSELSNM
Roda a sincronizacao agora (origem manual) e mostra o resumo.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELSNM()

    Local cRes := "" as Character

    MsgRun("Sincronizando cadastros com a Sellentt...", "Sellentt", {|| cRes := U_FXSELSNC("M")})
    MsgInfo(cRes, "Sellentt")

    If Type("oBrowse") == "O"
        oBrowse:Refresh()
    EndIf

Return

/*/{Protheus.doc} FXSELREP
Reprocessa o registro da linha posicionada: zera o hash do vinculo (ZS1) e
roda a sincronizacao, que reenvia esse registro.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELREP()

    Local cChave := AllTrim(ZS2->ZS2_CHAVE) as Character
    Local cEnt   := AllTrim(ZS2->ZS2_ENTIDA) as Character
    Local oCtl   := Nil

    If Empty(cChave) .Or. Empty(cEnt)
        MsgAlert("Esta linha nao se refere a um registro (ex.: GET de lista). Use 'Sincronizar agora'.", "Sellentt")
        Return
    EndIf

    If !MsgYesNo("Reenviar " + cEnt + " " + cChave + " para a Sellentt?", "Sellentt")
        Return
    EndIf

    oCtl := FxSelCtl():New(cEnt)
    oCtl:zeraHash(cChave)
    U_FXSELSNM()

Return

/*/{Protheus.doc} FXSELLEG
Legenda do browse.
@type User Function
@author Lucas
@since 30/11/2026
@return Nil
/*/
User Function FXSELLEG()

    Local aLeg := {} as Array

    aAdd(aLeg, {"BR_VERDE"   , "OK"})
    aAdd(aLeg, {"BR_VERMELHO", "Erro"})

    BrwLegenda(cCadastro, "Legenda", aLeg)

Return
