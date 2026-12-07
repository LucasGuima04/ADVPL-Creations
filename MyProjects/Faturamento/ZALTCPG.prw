#Include "Protheus.ch"

/*/{Protheus.doc} ZALTCPG
Botao "Alt Cond Pg" do pedido de venda (MATA410).
Abre uma tela para o usuario escolher a condicao de pagamento (SE4)
e grava em M->C5_CONDPAG, disparando os gatilhos do campo.
Chamado pelo ponto de entrada A410CONS.
@type user function
@author Lucas Guimaraes
@since 17/11/2026
/*/
User Function ZALTCPG()
    Local aArea    := GetArea()
    Local nTam     := TamSX3("E4_CODIGO")[1]
    Local cCond    := PadR(M->C5_CONDPAG, nTam)
    Local cDesc    := ""
    Local lOk      := .F.
    Local oDlg     := Nil
    Local oGetCond := Nil
    Local oSayDesc := Nil

    // So permite na inclusao/alteracao do pedido
    If !(INCLUI .Or. ALTERA)
        MsgInfo("A condicao de pagamento so pode ser alterada na inclusao ou alteracao do pedido.", "Alt Cond Pg")
        RestArea(aArea)
        Return
    EndIf

    cDesc := ZDescCond(cCond)

    DEFINE MSDIALOG oDlg TITLE "Alterar Condicao de Pagamento" FROM 0, 0 TO 160, 420 PIXEL

        @ 012, 010 SAY "Cond. Pagto:" SIZE 050, 010 OF oDlg PIXEL
        @ 010, 060 MSGET oGetCond VAR cCond SIZE 040, 010 OF oDlg PIXEL ;
            F3 "SE4" PICTURE "@!" ;
            VALID ZVldCond(cCond, @cDesc, oSayDesc)

        @ 030, 010 SAY "Descricao:" SIZE 050, 010 OF oDlg PIXEL
        @ 030, 060 SAY oSayDesc VAR cDesc SIZE 140, 010 OF oDlg PIXEL

        @ 055, 110 BUTTON "Confirmar" SIZE 045, 013 OF oDlg PIXEL ;
            ACTION ( Iif(ZVldCond(cCond, @cDesc, oSayDesc), (lOk := .T., oDlg:End()), Nil) )
        @ 055, 160 BUTTON "Cancelar"  SIZE 045, 013 OF oDlg PIXEL ;
            ACTION oDlg:End()

    ACTIVATE MSDIALOG oDlg CENTERED

    If lOk
        M->C5_CONDPAG := cCond

        // Dispara os gatilhos do campo, como se o usuario tivesse digitado
        If ExistTrigger("C5_CONDPAG")
            RunTrigger(1, Nil, Nil, , "C5_CONDPAG")
        EndIf

        GetDRefresh()
    EndIf

    RestArea(aArea)
Return

/*/{Protheus.doc} ZVldCond
Valida se a condicao existe na SE4 e nao esta bloqueada.
Atualiza a descricao exibida na tela.
/*/
Static Function ZVldCond(cCond, cDesc, oSayDesc)
    Local lRet := .T.

    If Empty(cCond)
        Help(Nil, Nil, "ZALTCPG", Nil, "Informe a condicao de pagamento.", 1, 0)
        lRet := .F.
    ElseIf !ExistCpo("SE4", cCond)
        lRet := .F.   // ExistCpo ja exibe o help de registro inexistente
    Else
        SE4->(DbSetOrder(1))
        If SE4->(DbSeek(xFilial("SE4") + cCond))
            If SE4->(FieldPos("E4_MSBLQL")) > 0 .And. SE4->E4_MSBLQL == "1"
                Help(Nil, Nil, "ZALTCPG", Nil, "Condicao de pagamento bloqueada.", 1, 0)
                lRet := .F.
            EndIf
        EndIf
    EndIf

    cDesc := Iif(lRet, ZDescCond(cCond), "")

    If oSayDesc <> Nil
        oSayDesc:Refresh()
    EndIf
Return lRet

/*/{Protheus.doc} ZDescCond
Retorna a descricao da condicao de pagamento.
/*/
Static Function ZDescCond(cCond)
Return AllTrim(Posicione("SE4", 1, xFilial("SE4") + cCond, "E4_DESCRI"))
