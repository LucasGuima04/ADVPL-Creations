#include "tlpp-core.th"
#include "totvs.ch"

//Posições do vetor de movimentos devolvido por fCarrega
#define M_FILIAL    1
#define M_DATA      2
#define M_CONTA     3
#define M_NOMECTA   4
#define M_HIST      5
#define M_DOC       6
#define M_TITULO    7
#define M_RECPAG    8
#define M_VALOR     9
#define M_NATUREZ  10
#define M_DESCNAT  11
#define M_BENEF    12
#define M_CLIFOR   13
#define M_CC       14
#define M_NOMECC   15
#define M_VENCTO   16
#define M_VLORIG   17
#define M_JUROS    18
#define M_DESCONTO 19
#define M_DTBAIXA  20
#define M_DIAS     21
#define M_TEMVENC  22
#define M_CONC     23
#define M_CATCUSTO 24
#define M_VLCUSTO  25
#define M_TIPODOC  26
#define M_VENCORI  27

//Posições do vetor de apuração devolvido por fApura
#define R_ENT       1
#define R_SAI       2
#define R_QTD       3
#define R_CUSTO     4
#define R_FAIXAS    5
#define R_FORNATR   6
#define R_DIAS      7
#define R_NATSAI    8
#define R_NATENT    9
#define R_CONTAS   10
#define R_BENEF    11
#define R_CC       12
#define R_ALERTAS  13
#define R_SEMNAT   14
#define R_JUROSTIT 15
#define R_PAGTIT   16
#define R_PAGATR   17
#define R_VLATR    18
#define R_DIASPOND 19
#define R_VLCUSTO  20
#define R_ATRMES   21
#define R_ATRIDX   22

//Categoria do custo financeiro que vem dos campos de juros e multa da baixa
#define CAT_TITULO "Juros e multas na baixa de t&iacute;tulos"

/*/{Protheus.doc} FXFIN001
Painel de Movimentação Bancária - relatório gerencial em HTML.

Nasceu da necessidade do financeiro de acrescentar ao extrato bancário
(FINR470) o vencimento, o valor original e os juros de cada pagamento. O
FINR470 não tem como mostrar isso: a consulta dele descarta, de propósito, os
movimentos de juros, multa e desconto (E5_TIPODOC JR, MT, DC etc.) e nunca lê
o título de origem (SE2/SE1). Além disso, ele trabalha uma conta por vez, e a
planilha mensal do financeiro era montada rodando o relatório conta a conta.

Este painel lê as mesmas movimentações do FINR470 (mesmos filtros de
E5_TIPODOC, situação, cheques e transferências), mas de todas as contas de uma
vez, e entrega:

- Indicadores do período, comparados com o período anterior de mesmo tamanho
  (ou o mês anterior, quando o filtro é um mês fechado)
- Custo financeiro: juros e multas pagos nas baixas de títulos, juros de
  antecipação, recompra, limite da conta, atraso e acordos, IOF e tarifas
- Pontualidade dos pagamentos: data da baixa contra o vencimento real
  (E2_VENCREA), em faixas de atraso, e os fornecedores que mais geraram juros
- Fluxo diário com saldo acumulado a partir do saldo bancário (SE8)
- Totais por conta, natureza, beneficiário e centro de custo
- Alertas de qualidade de cadastro: custo financeiro lançado em natureza que
  não é financeira, e saídas sem natureza
- Detalhamento com vencimento, valor original, juros/multa, desconto e dias
  de atraso de cada movimento

O custo financeiro lançado como movimento bancário avulso (sem título) é
reconhecido pelo histórico (fCatCusto), porque na base a natureza desses
lançamentos não é confiável: há juros de acordo em natureza de matéria-prima e
juros de limite da conta em natureza de IOF. O painel de alertas existe para
que o financeiro corrija a origem.

Filtros: filial, uma ou mais contas, período, natureza e centro de custo. Com natureza
ou centro de custo informado, o saldo bancário (SE8) não se aplica, porque
ele é da conta inteira: o painel esconde os saldos e o fluxo diário acumula
só o resultado do período (fFiltroMov).

O conteúdo é entregue ao TWebEngine por SetHtml, sem arquivo temporário, pelo
mesmo motivo de FXCPR001: AppServer e SmartClient podem estar em máquinas
diferentes.

Fonte autocontido: não depende de outros fontes nem de alteração de
dicionário. Basta compilar e cadastrar um item de menu para U_FXFIN001.

@type  Function
@author Lucas - BMTEC
@since 09/10/2026
@version 1.0
@return nil
/*/
User Function FXFIN001()

    Local aArea     := GetArea() as array
    Local aTamanho  := {} as array
    Local cFunBkp   := "" as character
    Local nJanLarg  := 0 as numeric
    Local nJanAltu  := 0 as numeric
    Local nLargCli  := 0 as numeric
    Local nPos      := 0 as numeric
    Local oPanelTop as object
    Local oWebChn   as object
    Local oFntLbl   := TFont():New("Tahoma", , -12) as object
    Local oFntTit   := TFont():New("Tahoma", , -13, , .T.) as object

    Private oDlgFin
    Private oWebEng
    Private aFilCod   := {}
    Private aCboFil   := {}
    Private cCboFil   := ""
    Private aCtaCod   := {}
    Private aCtaSel   := {}
    Private cTxtCta   := "Todas as contas"
    Private oGetCta
    Private dCboDtDe  := CToD("")
    Private dCboDtAte := CToD("")
    Private cCboNat   := Space(TamSX3("ED_CODIGO")[1])
    Private cDscNat   := ""
    Private cCboCC    := Space(TamSX3("CTT_CUSTO")[1])
    Private cDscCC    := ""
    Private oSaySub
    Private oSayNat
    Private oSayCC
    Private aMovAtu   := {}

    cFunBkp := FunName()
    SetFunName("FXFIN001")

    fMontaFil()
    fMontaCta()

    //Contexto inicial: filial logada, todas as contas e o mês corrente da
    //data base como período
    nPos := aScan(aFilCod, {|x| AllTrim(x) == AllTrim(cFilAnt)})

    If nPos == 0
        nPos := 1
    EndIf

    cCboFil   := aCboFil[nPos]
    dCboDtDe  := SToD(StrZero(Year(dDataBase), 4) + StrZero(Month(dDataBase), 2) + "01")
    dCboDtAte := dDataBase

    aTamanho := MsAdvSize()
    nJanLarg := aTamanho[5]
    nJanAltu := aTamanho[6]
    nLargCli := nJanLarg / 2

    oDlgFin := TDialog():New(0, 0, nJanAltu, nJanLarg, "Painel de Movimentação Bancária", , , , , , , , , .T.)

        oPanelTop := TPanel():New(0, 0, "", oDlgFin, , , , , RGB(255, 255, 255), 100, 76)
        oPanelTop:Align := CONTROL_ALIGN_TOP

        TSay():New(006, 008, {|| "Painel de Movimentação Bancária"}, oPanelTop, , oFntTit, , , , .T., RGB(31, 41, 55), , 300, 12)
        oSaySub := TSay():New(022, 008, {|| fSubTitulo()}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , nLargCli - 16, 10)

        //Filtros em linha própria, abaixo do título, como em FXCPR001
        TSay():New(042, 008, {|| "Filial:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 24, 10)
        TComboBox():New(040, 034, {|u| If(PCount() > 0, cCboFil := u, cCboFil)}, aCboFil, 170, 12, oPanelTop, , , , , , .T., oFntLbl)

        TSay():New(042, 212, {|| "Conta:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 26, 10)
        @ 040, 240 MSGET oGetCta VAR cTxtCta SIZE 150, 012 OF oPanelTop PIXEL FONT oFntLbl WHEN .F.
        TButton():New(040, 394, "Escolher", oPanelTop, {|| fEscCta()}, 40, 12, , oFntLbl, , .T.)

        TSay():New(042, 438, {|| "De:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 20, 10)
        @ 040, 456 MSGET dCboDtDe PICTURE "@D" SIZE 054, 012 OF oPanelTop PIXEL FONT oFntLbl VALID !Empty(dCboDtDe)

        TSay():New(042, 516, {|| "Até:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 24, 10)
        @ 040, 538 MSGET dCboDtAte PICTURE "@D" SIZE 054, 012 OF oPanelTop PIXEL FONT oFntLbl VALID !Empty(dCboDtAte) .And. dCboDtAte >= dCboDtDe

        TSay():New(060, 008, {|| "Natureza:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 34, 10)
        @ 058, 044 MSGET cCboNat PICTURE "@!" SIZE 060, 012 OF oPanelTop PIXEL FONT oFntLbl F3 "SED" HASBUTTON VALID fVldNat()
        oSayNat := TSay():New(060, 120, {|| cDscNat}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 170, 10)

        TSay():New(060, 300, {|| "C. Custo:"}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 32, 10)
        @ 058, 334 MSGET cCboCC PICTURE "@!" SIZE 070, 012 OF oPanelTop PIXEL FONT oFntLbl F3 "CTT" HASBUTTON VALID fVldCC()
        oSayCC := TSay():New(060, 420, {|| cDscCC}, oPanelTop, , oFntLbl, , , , .T., RGB(96, 102, 112), , 180, 10)

        TButton():New(040, 604, "Aplicar filtros", oPanelTop, {|| fRender()}, 70, 12, , oFntLbl, , .T.)

        TButton():New(004, nLargCli - 194, "Exportar para Excel", oPanelTop, {|| fExcel()}, 78, 12, , oFntLbl, , .T.)
        TButton():New(004, nLargCli - 112, "Atualizar", oPanelTop, {|| fRender()}, 48, 12, , oFntLbl, , .T.)
        TButton():New(004, nLargCli - 060, "Fechar", oPanelTop, {|| oDlgFin:End()}, 48, 12, , oFntLbl, , .T.)

        oWebChn := TWebChannel():New()
        oWebEng := TWebEngine():New(oDlgFin, 0, 0, 100, 100, /*cUrl*/, oWebChn:connect())
        oWebEng:Align := CONTROL_ALIGN_ALLCLIENT

        fRender()

    oDlgFin:Activate(, , , .T.)

    SetFunName(cFunBkp)
    RestArea(aArea)
Return

/*/{Protheus.doc} fMontaFil
Opções do filtro de filial: "Todas as filiais" mais as filiais da empresa
corrente. A primeira opção devolve código vazio, que fQuery entende como sem
filtro de filial.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return nil
/*/
Static Function fMontaFil()

    Local aAreaM0 := {} as array
    Local cDesc   := "" as character

    aFilCod := {""}
    aCboFil := {"Todas as filiais"}

    aAreaM0 := SM0->(GetArea())

    SM0->(DbGoTop())

    While !SM0->(EoF())

        If AllTrim(SM0->M0_CODIGO) == AllTrim(cEmpAnt)

            cDesc := AllTrim(SM0->M0_FILIAL)

            aAdd(aFilCod, AllTrim(SM0->M0_CODFIL))

            If Empty(cDesc)
                aAdd(aCboFil, AllTrim(SM0->M0_CODFIL))
            Else
                aAdd(aCboFil, AllTrim(SM0->M0_CODFIL) + " - " + cDesc)
            EndIf

        EndIf

        SM0->(DbSkip())

    EndDo

    RestArea(aAreaM0)

Return

/*/{Protheus.doc} fMontaCta
Contas do cadastro de bancos (SA6) oferecidas na escolha de contas
(fEscCta).

A leitura não filtra A6_FILIAL: com SA6 exclusiva, filtrar pela filial logada
esconderia as contas das outras filiais, e o painel aceita "Todas as
filiais". Uma mesma conta cadastrada em mais de uma filial aparece uma vez
só (GROUP BY).

Formato de aCtaCod: { { cBanco, cAgencia, cConta, cNome, cDesc }, ... }.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return nil
/*/
Static Function fMontaCta()

    Local cAlias := GetNextAlias() as character
    Local cQry   := "" as character
    Local cSA6   := RetSqlName("SA6") as character
    Local cDesc  := "" as character

    aCtaCod := {}

    cQry += " SELECT SA6.A6_COD, SA6.A6_AGENCIA, SA6.A6_NUMCON, MAX(SA6.A6_NREDUZ) NOME "
    cQry += "   FROM " + cSA6 + " SA6 "
    cQry += "  WHERE SA6.D_E_L_E_T_ = ' ' "
    cQry += "  GROUP BY SA6.A6_COD, SA6.A6_AGENCIA, SA6.A6_NUMCON "
    cQry += "  ORDER BY SA6.A6_COD, SA6.A6_AGENCIA, SA6.A6_NUMCON "

    cQry := ChangeQuery(cQry)

    DbUseArea(.T., "TOPCONN", TcGenQry(, , cQry), cAlias, .F., .T.)

    While !(cAlias)->(EoF())

        cDesc := AllTrim((cAlias)->A6_COD) + " / " + AllTrim((cAlias)->A6_AGENCIA) + " / " + AllTrim((cAlias)->A6_NUMCON)

        If !Empty((cAlias)->NOME)
            cDesc += " - " + AllTrim((cAlias)->NOME)
        EndIf

        aAdd(aCtaCod, {(cAlias)->A6_COD, (cAlias)->A6_AGENCIA, (cAlias)->A6_NUMCON, AllTrim((cAlias)->NOME), cDesc})

        (cAlias)->(DbSkip())

    EndDo

    (cAlias)->(DbCloseArea())

Return

/*/{Protheus.doc} fFilSel
Código da filial escolhida no filtro. Vazio significa todas as filiais.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, Código da filial, ou vazio para todas
/*/
Static Function fFilSel() as character

    Local cRet := "" as character
    Local nPos := 0 as numeric

    nPos := aScan(aCboFil, {|x| x == cCboFil})

    If nPos > 0
        cRet := aFilCod[nPos]
    EndIf

Return cRet

/*/{Protheus.doc} fCtaSel
Contas escolhidas no filtro. aCtaSel guarda as posições em aCtaCod; vazio
significa todas as contas.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return array, { { cBanco, cAgencia, cConta, cNome, cDesc }, ... }, vazio para todas
/*/
Static Function fCtaSel() as array

    Local aRet := {} as array
    Local nI   := 0 as numeric

    For nI := 1 To Len(aCtaSel)
        aAdd(aRet, aCtaCod[aCtaSel[nI]])
    Next

Return aRet

/*/{Protheus.doc} fEscCta
Janela de escolha das contas bancárias, com marcação de uma ou mais contas.

Sem nada escolhido antes (todas as contas), a lista abre toda marcada. Ao
confirmar com todas marcadas, a escolha volta a ser "Todas as contas", para
não levar à consulta uma lista enorme de condições.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@return nil
/*/
Static Function fEscCta()

    Local aLista  := {} as array
    Local nI      := 0 as numeric
    Local lOk     := .F. as logical
    Local oDlgCta as object
    Local oLbx    as object
    Local oOk     := LoadBitmap(GetResources(), "LBOK") as object
    Local oNo     := LoadBitmap(GetResources(), "LBNO") as object

    If Empty(aCtaCod)
        MsgStop("Não há contas no cadastro de bancos (SA6).", "Painel de Movimentação Bancária")
        Return
    EndIf

    //Itens da lista: { lMarcada, cBanco, cAgencia, cConta, cNome }, na
    //mesma ordem de aCtaCod
    For nI := 1 To Len(aCtaCod)
        aAdd(aLista, {Empty(aCtaSel) .Or. aScan(aCtaSel, nI) > 0,;
                      aCtaCod[nI][1], aCtaCod[nI][2], aCtaCod[nI][3], aCtaCod[nI][4]})
    Next

    oDlgCta := TDialog():New(0, 0, 440, 640, "Contas bancárias", , , , , , , , , .T.)

        @ 004, 004 LISTBOX oLbx FIELDS HEADER "", "Banco", "Agência", "Conta", "Nome" SIZE 312, 190 OF oDlgCta PIXEL ;
            ON DBLCLICK (aLista[oLbx:nAt][1] := !aLista[oLbx:nAt][1], oLbx:Refresh())

        oLbx:SetArray(aLista)
        oLbx:bLine := {|| {If(aLista[oLbx:nAt][1], oOk, oNo), aLista[oLbx:nAt][2], aLista[oLbx:nAt][3],;
                           aLista[oLbx:nAt][4], aLista[oLbx:nAt][5]}}

        TButton():New(200, 004, "Marcar todas", oDlgCta, {|| aEval(aLista, {|x| x[1] := .T.}), oLbx:Refresh()}, 50, 12, , , , .T.)
        TButton():New(200, 058, "Desmarcar todas", oDlgCta, {|| aEval(aLista, {|x| x[1] := .F.}), oLbx:Refresh()}, 56, 12, , , , .T.)
        TButton():New(200, 212, "Confirmar", oDlgCta, {|| If(aScan(aLista, {|x| x[1]}) > 0, (lOk := .T., oDlgCta:End()),;
                      MsgStop("Marque ao menos uma conta.", "Painel de Movimentação Bancária"))}, 50, 12, , , , .T.)
        TButton():New(200, 266, "Cancelar", oDlgCta, {|| oDlgCta:End()}, 50, 12, , , , .T.)

    oDlgCta:Activate(, , , .T.)

    If lOk

        aCtaSel := {}

        If aScan(aLista, {|x| !x[1]}) > 0
            For nI := 1 To Len(aLista)
                If aLista[nI][1]
                    aAdd(aCtaSel, nI)
                EndIf
            Next
        EndIf

        cTxtCta := fTxtCta()
        oGetCta:Refresh()

    EndIf

Return

/*/{Protheus.doc} fTxtCta
Texto das contas escolhidas, para o campo do filtro, o subtítulo, o
cabeçalho da página e o título da planilha.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@return character, "Todas as contas", a descrição da conta, ou as contas escolhidas
/*/
Static Function fTxtCta() as character

    Local cRet := "" as character
    Local aC   := {} as array
    Local nI   := 0 as numeric

    If Empty(aCtaSel)
        cRet := "Todas as contas"
    ElseIf Len(aCtaSel) == 1
        cRet := aCtaCod[aCtaSel[1]][5]
    ElseIf Len(aCtaSel) <= 4

        For nI := 1 To Len(aCtaSel)

            aC := aCtaCod[aCtaSel[nI]]

            If !Empty(cRet)
                cRet += ", "
            EndIf

            cRet += AllTrim(aC[1]) + "/" + AllTrim(aC[2]) + "/" + AllTrim(aC[3])

        Next

        cRet := cValToChar(Len(aCtaSel)) + " contas: " + cRet

    Else
        cRet := cValToChar(Len(aCtaSel)) + " contas selecionadas"
    EndIf

Return cRet

/*/{Protheus.doc} fCondCta
Condição SQL das contas escolhidas: uma comparação de banco, agência e
conta para cada uma, ligadas por OR.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@param aCta , array    , Contas escolhidas (fCtaSel). Vazio não filtra
@param cPref, character, Prefixo dos campos, com alias (ex.: "SE5.E5_")
@return character, Trecho " AND (...) ", ou vazio para todas as contas
/*/
Static Function fCondCta(aCta as array, cPref as character) as character

    Local cRet := "" as character
    Local nI   := 0 as numeric

    If Empty(aCta)
        Return ""
    EndIf

    For nI := 1 To Len(aCta)

        If !Empty(cRet)
            cRet += " OR "
        EndIf

        cRet += "(" + cPref + "BANCO = '" + aCta[nI][1] + "' AND " + cPref + "AGENCIA = '" + aCta[nI][2] + "'"
        cRet += " AND " + cPref + "CONTA = '" + aCta[nI][3] + "')"

    Next

Return " AND (" + cRet + ") "

/*/{Protheus.doc} fNomeCta
Nome reduzido de uma conta, procurado na lista do filtro de contas.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cBanco  , character, Código do banco
@param cAgencia, character, Agência
@param cConta  , character, Número da conta
@return character, Nome reduzido do banco (A6_NREDUZ), ou vazio
/*/
Static Function fNomeCta(cBanco as character, cAgencia as character, cConta as character) as character

    Local cRet := "" as character
    Local nPos := 0 as numeric

    nPos := aScan(aCtaCod, {|x| AllTrim(x[1]) == AllTrim(cBanco) .And. AllTrim(x[2]) == AllTrim(cAgencia) .And. AllTrim(x[3]) == AllTrim(cConta)})

    If nPos > 0
        cRet := aCtaCod[nPos][4]
    EndIf

Return cRet

/*/{Protheus.doc} fSubTitulo
Linha de contexto exibida abaixo do título da janela.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, Texto do subtítulo
/*/
Static Function fSubTitulo() as character

    Local cRet := "" as character

    cRet := "Empresa " + cEmpAnt + "     " + cCboFil + "     " + cTxtCta + fTxtFiltro("     ", .F.) + "     Período: "
    cRet += fFmtData(DToS(dCboDtDe)) + " a " + fFmtData(DToS(dCboDtAte))

Return cRet

/*/{Protheus.doc} fFiltroMov
Indica se há filtro de natureza ou centro de custo. Com ele, o saldo
bancário não se aplica: o SE8 guarda o saldo da conta inteira.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@return logical, .T. quando natureza ou centro de custo está informado
/*/
Static Function fFiltroMov() as logical
Return !Empty(cCboNat) .Or. !Empty(cCboCC)

/*/{Protheus.doc} fTxtFiltro
Texto dos filtros de natureza e centro de custo, para subtítulo, cabeçalho
da página e título da planilha. Cada filtro informado vem precedido de cSep.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@param cSep , character, Separador colocado antes de cada filtro
@param lHtml, logical  , .T. escapa o texto para HTML
@return character, Texto dos filtros, ou vazio sem filtro
/*/
Static Function fTxtFiltro(cSep as character, lHtml as logical) as character

    Local cRet := "" as character
    Local cTxt := "" as character

    If !Empty(cCboNat)

        cTxt := "Natureza " + AllTrim(cCboNat)

        If !Empty(cDscNat)
            cTxt += " - " + cDscNat
        EndIf

        cRet += cSep + If(lHtml, fEsc(cTxt), cTxt)

    EndIf

    If !Empty(cCboCC)

        cTxt := "C. Custo " + AllTrim(cCboCC)

        If !Empty(cDscCC)
            cTxt += " - " + cDscCC
        EndIf

        cRet += cSep + If(lHtml, fEsc(cTxt), cTxt)

    EndIf

Return cRet

/*/{Protheus.doc} fVldNat
Validação do filtro de natureza: vazio vale como todas; preenchido precisa
existir na SED. Atualiza a descrição exibida ao lado do campo.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@return logical, .T. quando o código é válido
/*/
Static Function fVldNat() as logical

    Local aCad := {} as array
    Local lRet := .T. as logical

    cDscNat := ""

    If !Empty(cCboNat)

        aCad := fDescCad("SED", "ED_FILIAL", "ED_CODIGO", "ED_DESCRIC", cCboNat)

        If aCad[1]
            cDscNat := aCad[2]
        Else
            MsgStop("Natureza " + AllTrim(cCboNat) + " não encontrada.", "Painel de Movimentação Bancária")
            lRet := .F.
        EndIf

    EndIf

    oSayNat:Refresh()

Return lRet

/*/{Protheus.doc} fVldCC
Validação do filtro de centro de custo: vazio vale como todos; preenchido
precisa existir na CTT. Atualiza a descrição exibida ao lado do campo.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@return logical, .T. quando o código é válido
/*/
Static Function fVldCC() as logical

    Local aCad := {} as array
    Local lRet := .T. as logical

    cDscCC := ""

    If !Empty(cCboCC)

        aCad := fDescCad("CTT", "CTT_FILIAL", "CTT_CUSTO", "CTT_DESC01", cCboCC)

        If aCad[1]
            cDscCC := aCad[2]
        Else
            MsgStop("Centro de custo " + AllTrim(cCboCC) + " não encontrado.", "Painel de Movimentação Bancária")
            lRet := .F.
        EndIf

    EndIf

    oSayCC:Refresh()

Return lRet

/*/{Protheus.doc} fDescCad
Procura um código num cadastro e devolve a descrição.

A leitura não filtra a filial, só a usa como preferência de desempate, pelo
mesmo motivo de fMontaCta e das subconsultas de fQuery: o painel aceita
"Todas as filiais" e o modo de compartilhamento de SED e CTT varia.

@type  Static Function
@author Lucas - BMTEC
@since 27/10/2026
@param cTab    , character, Tabela (SED, CTT)
@param cCpoFil , character, Campo de filial
@param cCpoCod , character, Campo do código
@param cCpoDesc, character, Campo da descrição
@param cCod    , character, Código procurado
@return array, { lEncontrou, cDescricao }
/*/
Static Function fDescCad(cTab as character, cCpoFil as character, cCpoCod as character,;
                         cCpoDesc as character, cCod as character) as array

    Local aRet   := {.F., ""} as array
    Local cAlias := GetNextAlias() as character
    Local cQry   := "" as character

    cQry += " SELECT " + cCpoDesc + " DESCR "
    cQry += "   FROM " + RetSqlName(cTab)
    cQry += "  WHERE D_E_L_E_T_ = ' ' "
    cQry += "    AND RTRIM(" + cCpoCod + ") = '" + StrTran(AllTrim(cCod), "'", "''") + "' "
    cQry += "  ORDER BY CASE WHEN " + cCpoFil + " = '" + xFilial(cTab) + "' THEN 0 ELSE 1 END "

    cQry := ChangeQuery(cQry)

    DbUseArea(.T., "TOPCONN", TcGenQry(, , cQry), cAlias, .F., .T.)

    If !(cAlias)->(EoF())
        aRet := {.T., AllTrim((cAlias)->DESCR)}
    EndIf

    (cAlias)->(DbCloseArea())

Return aRet

/*/{Protheus.doc} fRender
Apura o período escolhido e entrega o HTML ao componente web.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return nil
/*/
Static Function fRender()

    Local cHtml := "" as character

    If oWebEng == Nil
        Return
    EndIf

    If Empty(dCboDtDe) .Or. Empty(dCboDtAte) .Or. dCboDtAte < dCboDtDe
        MsgStop("Informe um período válido: a data final não pode ser anterior à inicial.",;
                "Painel de Movimentação Bancária")
        Return
    EndIf

    MsgRun("Apurando a movimentação bancária...", "Painel de Movimentação Bancária",;
           {|| cHtml := fHtmlAtual()})

    oWebEng:SetHtml(cHtml)
    oSaySub:Refresh()

Return

/*/{Protheus.doc} fHtmlAtual
Monta o HTML da página para os filtros correntes.

Apura também o período anterior de mesmo tamanho, que alimenta a comparação
dos indicadores. A montagem fica protegida por Try/Catch: uma falha na
consulta não pode fechar a janela sem explicação.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, Documento HTML completo
/*/
Static Function fHtmlAtual() as character

    Local aCta    := {} as array
    Local aMov    := {} as array
    Local aMovAnt := {} as array
    Local aSld    := {} as array
    Local aRes    := {} as array
    Local aResAnt := {} as array
    Local aPerAnt := {} as array
    Local cFilSel := "" as character
    Local cNatSel := "" as character
    Local cCCSel  := "" as character
    Local cHtml   := "" as character
    Local oError as object

    aMovAtu := {}

    Try

        cFilSel := fFilSel()
        aCta    := fCtaSel()
        cNatSel := AllTrim(cCboNat)
        cCCSel  := AllTrim(cCboCC)
        aPerAnt := fPerAnt(dCboDtDe, dCboDtAte)

        aMov    := fCarrega(cFilSel, aCta, cNatSel, cCCSel, DToS(dCboDtDe), DToS(dCboDtAte))

        //Saldo do SE8 é da conta inteira: com filtro de natureza ou centro
        //de custo ele não se aplica
        If !fFiltroMov()
            aSld := fSaldoIni(cFilSel, aCta, DToS(dCboDtDe))
        EndIf

        aRes    := fApura(aMov, aSld)

        aMovAnt := fCarrega(cFilSel, aCta, cNatSel, cCCSel, DToS(aPerAnt[1]), DToS(aPerAnt[2]))
        aResAnt := fApura(aMovAnt, {})

        aMovAtu := aMov
        cHtml   := fHtml(aMov, aRes, aResAnt, aSld, aPerAnt)

    Catch oError

        FWLogMsg("ERROR", /*cTransactionId*/, "FXFIN001", "fHtmlAtual", /*cStep*/, "01",;
                 "Falha ao apurar a movimentação bancária: " + oError:Description, 0, 0, {})

        cHtml := fHtmlErro(oError:Description)

    EndTry

Return cHtml

/*/{Protheus.doc} fPerAnt
Período de comparação dos indicadores.

Quando o filtro é um mês fechado (do dia 1 ao último dia do mês), compara com
o mês anterior inteiro. Nos demais casos, compara com o mesmo número de dias
imediatamente anterior à data inicial.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param dIni, date, Data inicial do filtro
@param dFim, date, Data final do filtro
@return array, { dIniAnterior, dFimAnterior }
/*/
Static Function fPerAnt(dIni as date, dFim as date) as array

    Local dIniAnt := CToD("") as date
    Local dFimAnt := CToD("") as date
    Local nDias   := 0 as numeric
    Local lMesFec := .F. as logical

    lMesFec := Day(dIni) == 1 .And. Left(DToS(dIni), 6) == Left(DToS(dFim), 6) .And. Month(dFim + 1) <> Month(dFim)

    dFimAnt := dIni - 1

    If lMesFec
        dIniAnt := SToD(Left(DToS(dFimAnt), 6) + "01")
    Else
        nDias   := DateDiffDay(dIni, dFim) + 1
        dIniAnt := dIni - nDias
    EndIf

Return {dIniAnt, dFimAnt}

/*/{Protheus.doc} fTab14
Espécies de moeda da tabela 14 do SX5, separadas por "/".

Replica FR470Tab14 do FINR470 (ramo Brasil): a lista é usada no mesmo filtro
de transferências sem número de título que o extrato padrão aplica.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, Espécies separadas por "/"
/*/
Static Function fTab14() as character

    Local aRetSX5 := {} as array
    Local cRet    := "" as character
    Local nX      := 0 as numeric

    aRetSX5 := FWGetSX5("14", , "pt-br")

    For nX := 1 To Len(aRetSX5)

        If !Empty(cRet)
            cRet += "/"
        EndIf

        cRet += SubStr(AllTrim(aRetSX5[nX][3]), 1, 2)

    Next

Return cRet

/*/{Protheus.doc} fQuery
Monta a consulta das movimentações bancárias do período.

Os filtros de SE5 reproduzem a consulta do FINR470 (ReportPrint), para que os
números deste painel batam com o extrato padrão de cada conta:

- E5_TIPODOC fora de DC, JR, MT, CM, D2, J2, M2, V2, C2, CP, TL, BA, I2, EI,
  VA, e VL de título VP. Os juros e a multa das baixas não se perdem: eles
  estão nos campos E5_VLJUROS e E5_VLMULTA do próprio movimento da baixa
- Sem cheques cancelados (E5_NUMCHEQ iniciado por "*"), sem movimento
  cancelado (E5_SITUACA = 'C') e sem valor zero
- Estorno de compensação a pagar (ES com E5_MOTBX = 'CMP') fora
- Movimentos em C1..C5/CH sem cheque, fora transferências, fora
- Transferências canceladas e transferências sem título em moeda fora da
  tabela 14 fora
- PA gerado pelo FINA090 com cheque fora
- Estorno (ES) que tem o V2 correspondente fora, mesma regra que o FINR470
  aplica no laço de impressão, aqui resolvida por NOT EXISTS

Diferente do FINR470, a consulta aceita várias contas de uma vez: sem conta
escolhida, traz todas as que tiverem movimento (E5_BANCO preenchido).

O filtro de centro de custo usa a mesma expressão exibida no painel
(E5_CCUSTO, depois E5_CCD, depois E5_CCC).

Descrição da natureza e do centro de custo saem por subconsulta TOP 1 com a
filial como preferência de desempate, mesma técnica de FXCPR001, porque o
modo de compartilhamento de SED e CTT varia entre ambientes.

O centro de custo vem de E5_CCUSTO; quando vazio, de E5_CCD e depois de
E5_CCC (movimentos do FINA100 gravam débito e crédito separados).

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cFilSel, character, Código da filial. Vazio traz todas as filiais
@param aCta   , array    , Contas escolhidas (fCtaSel). Vazio traz todas
@param cNat   , character, Natureza. Vazio traz todas
@param cCC    , character, Centro de custo. Vazio traz todos
@param cDtIni , character, Data inicial (E5_DTDISPO) em AAAAMMDD
@param cDtFim , character, Data final (E5_DTDISPO) em AAAAMMDD
@return character, Instrução SQL
/*/
Static Function fQuery(cFilSel as character, aCta as array, cNat as character, cCC as character,;
                       cDtIni as character, cDtFim as character) as character

    Local cQry   := "" as character
    Local cSE5   := RetSqlName("SE5") as character
    Local cSED   := RetSqlName("SED") as character
    Local cCTT   := RetSqlName("CTT") as character
    Local cTab14 := "" as character

    cTab14 := fTab14()

    cQry += " SELECT SE5.E5_FILIAL, SE5.E5_FILORIG, SE5.E5_DTDISPO, SE5.E5_DATA, "
    cQry += "        SE5.E5_BANCO, SE5.E5_AGENCIA, SE5.E5_CONTA, SE5.E5_HISTOR, "
    cQry += "        SE5.E5_NUMCHEQ, SE5.E5_DOCUMEN, SE5.E5_PREFIXO, SE5.E5_NUMERO, "
    cQry += "        SE5.E5_PARCELA, SE5.E5_TIPO, SE5.E5_TIPODOC, SE5.E5_RECPAG, "
    cQry += "        SE5.E5_VALOR, SE5.E5_NATUREZ, SE5.E5_BENEF, SE5.E5_CLIFOR, "
    cQry += "        SE5.E5_LOJA, SE5.E5_RECONC, SE5.E5_VLJUROS, SE5.E5_VLMULTA, "
    cQry += "        SE5.E5_VLDESCO, "

    cQry += "        CASE WHEN SE5.E5_CCUSTO <> ' ' THEN SE5.E5_CCUSTO "
    cQry += "             WHEN SE5.E5_CCD    <> ' ' THEN SE5.E5_CCD "
    cQry += "             ELSE SE5.E5_CCC END CC, "

    cQry += "        (SELECT TOP 1 SEDX.ED_DESCRIC "
    cQry += "           FROM " + cSED + " SEDX "
    cQry += "          WHERE SEDX.D_E_L_E_T_ = ' ' "
    cQry += "            AND RTRIM(SEDX.ED_CODIGO) = RTRIM(SE5.E5_NATUREZ) "
    cQry += "       ORDER BY CASE WHEN SEDX.ED_FILIAL = SE5.E5_FILIAL THEN 0 ELSE 1 END) DESCNAT, "

    cQry += "        (SELECT TOP 1 CTTX.CTT_DESC01 "
    cQry += "           FROM " + cCTT + " CTTX "
    cQry += "          WHERE CTTX.D_E_L_E_T_ = ' ' "
    cQry += "            AND RTRIM(CTTX.CTT_CUSTO) = RTRIM(CASE WHEN SE5.E5_CCUSTO <> ' ' THEN SE5.E5_CCUSTO "
    cQry += "                                                   WHEN SE5.E5_CCD    <> ' ' THEN SE5.E5_CCD "
    cQry += "                                                   ELSE SE5.E5_CCC END) "
    cQry += "       ORDER BY CASE WHEN CTTX.CTT_FILIAL = SE5.E5_FILIAL THEN 0 ELSE 1 END) NOMECC "

    cQry += "   FROM " + cSE5 + " SE5 "
    cQry += "  WHERE SE5.D_E_L_E_T_ = ' ' "
    cQry += "    AND SE5.E5_DTDISPO BETWEEN '" + cDtIni + "' AND '" + cDtFim + "' "
    cQry += "    AND SE5.E5_BANCO <> ' ' "

    If !Empty(cFilSel)
        cQry += " AND SE5.E5_FILIAL = '" + xFilial("SE5", cFilSel) + "' "
    EndIf

    cQry += fCondCta(aCta, "SE5.E5_")

    If !Empty(cNat)
        cQry += " AND RTRIM(SE5.E5_NATUREZ) = '" + cNat + "' "
    EndIf

    If !Empty(cCC)
        cQry += " AND RTRIM(CASE WHEN SE5.E5_CCUSTO <> ' ' THEN SE5.E5_CCUSTO "
        cQry += "                WHEN SE5.E5_CCD    <> ' ' THEN SE5.E5_CCD "
        cQry += "                ELSE SE5.E5_CCC END) = '" + cCC + "' "
    EndIf

    //Filtros do FINR470
    cQry += "    AND NOT (SE5.E5_TIPODOC = 'PA' AND SE5.E5_ORIGEM = 'FINA090' AND SE5.E5_NUMCHEQ <> ' ') "
    cQry += "    AND SE5.E5_TIPODOC NOT IN ('DC','JR','MT','CM','D2','J2','M2','V2','C2','CP','TL','BA','I2','EI','VA') "
    cQry += "    AND (SE5.E5_TIPODOC <> 'VL' OR SE5.E5_TIPO <> 'VP') "
    cQry += "    AND NOT (SE5.E5_TIPODOC = 'ES' AND SE5.E5_RECPAG = 'P' AND SE5.E5_MOTBX = 'CMP') "
    cQry += "    AND NOT (SE5.E5_MOEDA IN ('C1','C2','C3','C4','C5','CH') AND SE5.E5_NUMCHEQ = ' ' AND SE5.E5_TIPODOC NOT IN ('TR','TE')) "
    cQry += "    AND NOT (SE5.E5_TIPODOC IN ('TR','TE') AND (SE5.E5_NUMCHEQ LIKE '*%' OR SE5.E5_DOCUMEN LIKE '*%')) "

    If !Empty(cTab14)
        cQry += " AND NOT (SE5.E5_TIPODOC IN ('TR','TE') AND SE5.E5_NUMERO = ' ' AND SE5.E5_MOEDA NOT IN " + FormatIn(cTab14, "/") + ") "
    EndIf

    cQry += "    AND SE5.E5_VALOR <> 0 "
    cQry += "    AND SE5.E5_SITUACA <> 'C' "
    cQry += "    AND SE5.E5_NUMCHEQ NOT LIKE '*%' "

    //Estorno com V2 correspondente (FINR470, laço de ReportPrint)
    cQry += "    AND NOT (SE5.E5_TIPODOC = 'ES' AND EXISTS ( "
    cQry += "             SELECT 1 FROM " + cSE5 + " SE5V "
    cQry += "              WHERE SE5V.D_E_L_E_T_ = ' ' "
    cQry += "                AND SE5V.E5_FILIAL  = SE5.E5_FILIAL "
    cQry += "                AND SE5V.E5_PREFIXO = SE5.E5_PREFIXO "
    cQry += "                AND SE5V.E5_NUMERO  = SE5.E5_NUMERO "
    cQry += "                AND SE5V.E5_PARCELA = SE5.E5_PARCELA "
    cQry += "                AND SE5V.E5_TIPO    = SE5.E5_TIPO "
    cQry += "                AND SE5V.E5_CLIFOR  = SE5.E5_CLIFOR "
    cQry += "                AND SE5V.E5_LOJA    = SE5.E5_LOJA "
    cQry += "                AND SE5V.E5_SEQ     = SE5.E5_SEQ "
    cQry += "                AND SE5V.E5_TIPODOC = 'V2')) "

    cQry += "  ORDER BY SE5.E5_DTDISPO, SE5.E5_BANCO, SE5.E5_AGENCIA, SE5.E5_CONTA, SE5.R_E_C_N_O_ "

Return cQry

/*/{Protheus.doc} fCarrega
Executa a consulta e devolve um vetor com um item por movimento, já
enriquecido com o título de origem e a classificação de custo financeiro.

Cada item segue as posições M_* definidas no início do fonte.

O título de origem é posicionado por MsSeek, e não por JOIN, do mesmo jeito
que o FINR470 faz: xFilial(cTabela, E5_FILORIG) resolve qualquer modo de
compartilhamento de SE1/SE2, coisa que uma condição fixa de filial no JOIN
não garante. A escolha entre SE2 e SE1 segue o FINR470: pagamento que não é
estorno, ou recebimento que é estorno, vai para SE2.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cFilSel, character, Código da filial. Vazio traz todas as filiais
@param aCta   , array    , Contas escolhidas (fCtaSel). Vazio traz todas
@param cNat   , character, Natureza. Vazio traz todas
@param cCC    , character, Centro de custo. Vazio traz todos
@param cDtIni , character, Data inicial em AAAAMMDD
@param cDtFim , character, Data final em AAAAMMDD
@return array, Movimentos do período
/*/
Static Function fCarrega(cFilSel as character, aCta as array, cNat as character, cCC as character,;
                         cDtIni as character, cDtFim as character) as array

    Local aRet     := {} as array
    Local aTit     := {} as array
    Local aItem    := {} as array
    Local cAlias   := GetNextAlias() as character
    Local cQry     := "" as character
    Local cDoc     := "" as character
    Local cTitulo  := "" as character
    Local cBenef   := "" as character
    Local cCat     := "" as character
    Local cTbl     := "" as character
    Local cFilOrig := "" as character
    Local nVal     := 0 as numeric
    Local nJuros   := 0 as numeric
    Local nVlCusto := 0 as numeric
    Local nDias    := 0 as numeric
    Local lTemVenc := .F. as logical
    Local lSaida   := .F. as logical

    cQry := ChangeQuery(fQuery(cFilSel, aCta, cNat, cCC, cDtIni, cDtFim))

    DbUseArea(.T., "TOPCONN", TcGenQry(, , cQry), cAlias, .F., .T.)

    SE1->(DbSetOrder(1))
    SE2->(DbSetOrder(1))

    While !(cAlias)->(EoF())

        nVal   := fNum((cAlias)->E5_VALOR)
        nJuros := fNum((cAlias)->E5_VLJUROS) + fNum((cAlias)->E5_VLMULTA)
        lSaida := (cAlias)->E5_RECPAG == "P"

        //Documento e título no mesmo formato do FINR470
        If Empty((cAlias)->E5_NUMCHEQ)
            cDoc := AllTrim((cAlias)->E5_DOCUMEN)
        Else
            cDoc := AllTrim((cAlias)->E5_NUMCHEQ)
        EndIf

        cTitulo := ""

        If !Empty((cAlias)->E5_NUMERO)

            cTitulo := AllTrim((cAlias)->E5_PREFIXO)

            If !Empty(cTitulo)
                cTitulo += "-"
            EndIf

            cTitulo += AllTrim((cAlias)->E5_NUMERO)

            If !Empty((cAlias)->E5_PARCELA)
                cTitulo += "-" + AllTrim((cAlias)->E5_PARCELA)
            EndIf

        EndIf

        //Título de origem: vencimento real, valor original, nome e vencimento
        aTit     := {"", 0, "", ""}
        lTemVenc := .F.
        nDias    := 0

        If !Empty((cAlias)->E5_NUMERO)

            If ((cAlias)->E5_RECPAG == "P" .And. (cAlias)->E5_TIPODOC != "ES") .Or.;
               ((cAlias)->E5_RECPAG == "R" .And. (cAlias)->E5_TIPODOC == "ES")
                cTbl := "SE2"
            Else
                cTbl := "SE1"
            EndIf

            cFilOrig := (cAlias)->E5_FILORIG

            If Empty(cFilOrig)
                cFilOrig := (cAlias)->E5_FILIAL
            EndIf

            aTit := fBuscaTit(cTbl, cFilOrig, (cAlias)->E5_PREFIXO, (cAlias)->E5_NUMERO, (cAlias)->E5_PARCELA,;
                              (cAlias)->E5_TIPO, (cAlias)->E5_CLIFOR, (cAlias)->E5_LOJA)

            If !Empty(aTit[1]) .And. !Empty((cAlias)->E5_DATA)
                lTemVenc := .T.
                nDias    := SToD((cAlias)->E5_DATA) - SToD(aTit[1])
            EndIf

        EndIf

        cBenef := AllTrim((cAlias)->E5_BENEF)

        If Empty(cBenef)
            cBenef := AllTrim(aTit[3])
        EndIf

        //Custo financeiro: o histórico tem prioridade; sem categoria pelo
        //histórico, os juros e a multa da baixa do título viram o custo. Os
        //dois nunca somam juntos na mesma linha, para não contar duas vezes
        cCat     := ""
        nVlCusto := 0

        If lSaida .And. (cAlias)->E5_TIPODOC != "ES"

            cCat := fCatCusto((cAlias)->E5_HISTOR, (cAlias)->DESCNAT)

            If !Empty(cCat)
                nVlCusto := nVal
            ElseIf nJuros > 0
                cCat     := CAT_TITULO
                nVlCusto := nJuros
            EndIf

        EndIf

        aItem := Array(M_VENCORI)

        aItem[M_FILIAL]   := AllTrim((cAlias)->E5_FILIAL)
        aItem[M_DATA]     := AllTrim((cAlias)->E5_DTDISPO)
        aItem[M_CONTA]    := AllTrim((cAlias)->E5_BANCO) + "/" + AllTrim((cAlias)->E5_AGENCIA) + "/" + AllTrim((cAlias)->E5_CONTA)
        aItem[M_NOMECTA]  := fNomeCta((cAlias)->E5_BANCO, (cAlias)->E5_AGENCIA, (cAlias)->E5_CONTA)
        aItem[M_HIST]     := AllTrim((cAlias)->E5_HISTOR)
        aItem[M_DOC]      := cDoc
        aItem[M_TITULO]   := cTitulo
        aItem[M_RECPAG]   := (cAlias)->E5_RECPAG
        aItem[M_VALOR]    := nVal
        aItem[M_NATUREZ]  := AllTrim((cAlias)->E5_NATUREZ)
        aItem[M_DESCNAT]  := AllTrim((cAlias)->DESCNAT)
        aItem[M_BENEF]    := cBenef
        aItem[M_CLIFOR]   := ""
        aItem[M_CC]       := AllTrim((cAlias)->CC)
        aItem[M_NOMECC]   := AllTrim((cAlias)->NOMECC)
        aItem[M_VENCTO]   := aTit[1]
        aItem[M_VLORIG]   := aTit[2]
        aItem[M_JUROS]    := nJuros
        aItem[M_DESCONTO] := fNum((cAlias)->E5_VLDESCO)
        aItem[M_DTBAIXA]  := AllTrim((cAlias)->E5_DATA)
        aItem[M_DIAS]     := nDias
        aItem[M_TEMVENC]  := lTemVenc
        aItem[M_CONC]     := !Empty((cAlias)->E5_RECONC)
        aItem[M_CATCUSTO] := cCat
        aItem[M_VLCUSTO]  := nVlCusto
        aItem[M_TIPODOC]  := AllTrim((cAlias)->E5_TIPODOC)
        aItem[M_VENCORI]  := aTit[4]

        If !Empty((cAlias)->E5_CLIFOR)
            aItem[M_CLIFOR] := AllTrim((cAlias)->E5_CLIFOR) + "/" + AllTrim((cAlias)->E5_LOJA)
        EndIf

        aAdd(aRet, aItem)

        (cAlias)->(DbSkip())

    EndDo

    (cAlias)->(DbCloseArea())

Return aRet

/*/{Protheus.doc} fBuscaTit
Posiciona o título de origem de um movimento e devolve os dados usados no
relatório. Pesquisa como o FINR470: xFilial da tabela na filial de origem do
movimento, índice 1.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cTbl    , character, "SE1" ou "SE2"
@param cFilOrig, character, Filial de origem do movimento
@param cPrefixo, character, E5_PREFIXO
@param cNumero , character, E5_NUMERO
@param cParcela, character, E5_PARCELA
@param cTipo   , character, E5_TIPO
@param cCliFor , character, E5_CLIFOR
@param cLoja   , character, E5_LOJA
@return array, { cVencReal AAAAMMDD, nValorOriginal, cNome, cVencto AAAAMMDD }, vazio quando não encontra
/*/
Static Function fBuscaTit(cTbl as character, cFilOrig as character, cPrefixo as character, cNumero as character,;
                          cParcela as character, cTipo as character, cCliFor as character, cLoja as character) as array

    Local aRet := {"", 0, "", ""} as array

    If cTbl == "SE2"

        If SE2->(MsSeek(xFilial("SE2", cFilOrig) + cPrefixo + cNumero + cParcela + cTipo + cCliFor + cLoja))
            aRet := {DToS(SE2->E2_VENCREA), SE2->E2_VALOR, AllTrim(SE2->E2_NOMFOR), DToS(SE2->E2_VENCTO)}
        EndIf

    Else

        //Índice 1 da SE1 não tem cliente e loja: a conferência é feita depois
        If SE1->(MsSeek(xFilial("SE1", cFilOrig) + cPrefixo + cNumero + cParcela + cTipo))

            If Empty(cCliFor) .Or. (SE1->E1_CLIENTE == cCliFor .And. SE1->E1_LOJA == cLoja)
                aRet := {DToS(SE1->E1_VENCREA), SE1->E1_VALOR, AllTrim(SE1->E1_NOMCLI), DToS(SE1->E1_VENCTO)}
            EndIf

        EndIf

    EndIf

Return aRet

/*/{Protheus.doc} fCatCusto
Classifica uma saída como custo financeiro a partir do histórico.

Na base da SAFRA, a natureza desses lançamentos não é confiável: há juros de
acordo em natureza de matéria-prima e juros de limite da conta em natureza de
IOF. Por isso o histórico manda, e a natureza só entra para reconhecer
tarifas lançadas em despesas bancárias.

Ordem das regras (a primeira que casar vence):
1. JURO + ANTECIP/DESCONTO/DESC.  -> juros de antecipação e desconto
2. JURO + RECOMPRA                -> juros de recompra
3. JURO + LIMITE/LIM /EXCESSO/CHEQUE ESPECIAL -> juros de limite da conta
4. JURO (demais)                  -> juros de atraso e acordos
5. MULTA                          -> multas
6. IOF                            -> IOF
7. TARIF/TAR./natureza DESPESAS BANCARIAS -> tarifas e despesas bancárias

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cHist   , character, Histórico do movimento (E5_HISTOR)
@param cDescNat, character, Descrição da natureza (ED_DESCRIC)
@return character, Categoria (com entidades HTML), ou vazio se não é custo financeiro
/*/
Static Function fCatCusto(cHist as character, cDescNat as character) as character

    Local cRet := "" as character
    Local cH   := "" as character
    Local cN   := "" as character

    cH := " " + Upper(AllTrim(cHist)) + " "
    cN := Upper(AllTrim(cDescNat))

    If "JURO" $ cH

        If "ANTECIP" $ cH .Or. "DESCONTO" $ cH .Or. "DESC." $ cH
            cRet := "Juros de antecipa&ccedil;&atilde;o e desconto"
        ElseIf "RECOMPRA" $ cH
            cRet := "Juros de recompra"
        ElseIf "LIMITE" $ cH .Or. " LIM " $ cH .Or. "EXCESSO" $ cH .Or. "CHEQUE ESPECIAL" $ cH
            cRet := "Juros de limite da conta"
        Else
            cRet := "Juros de atraso e acordos"
        EndIf

    ElseIf "MULTA" $ cH
        cRet := "Multas"
    ElseIf "IOF " $ cH
        cRet := "IOF"
    ElseIf "TARIF" $ cH .Or. " TAR." $ cH .Or. "DESPESAS BANCARIAS" $ cN
        cRet := "Tarifas e despesas banc&aacute;rias"
    EndIf

Return cRet

/*/{Protheus.doc} fSaldoIni
Saldo bancário de cada conta no dia anterior ao início do período.

Mesma fonte do FINR470: o último saldo gravado em SE8 com E8_DTSALAT anterior
à data inicial. Com SE8 exclusiva e filtro "Todas as filiais", soma o último
saldo de cada filial, como faz CalcSldIni do FINR470.

O saldo depende de SE8 estar atualizada (FINA210 - Recálculo de saldos
bancários). Por isso a página avisa que o saldo vem do SE8.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cFilSel, character, Código da filial. Vazio considera todas
@param aCta   , array    , Contas escolhidas (fCtaSel). Vazio traz todas
@param cDtIni , character, Data inicial do período em AAAAMMDD
@return array, { { cChaveConta "banco/agencia/conta", nSaldo }, ... }
/*/
Static Function fSaldoIni(cFilSel as character, aCta as array, cDtIni as character) as array

    Local aRet   := {} as array
    Local cAlias := GetNextAlias() as character
    Local cQry   := "" as character
    Local cSE8   := RetSqlName("SE8") as character

    cQry += " SELECT SE8.E8_BANCO, SE8.E8_AGENCIA, SE8.E8_CONTA, SUM(SE8.E8_SALATUA) SALDO "
    cQry += "   FROM " + cSE8 + " SE8 "
    cQry += "  WHERE SE8.D_E_L_E_T_ = ' ' "
    cQry += "    AND SE8.E8_DTSALAT = (SELECT MAX(SE8M.E8_DTSALAT) "
    cQry += "                            FROM " + cSE8 + " SE8M "
    cQry += "                           WHERE SE8M.D_E_L_E_T_ = ' ' "
    cQry += "                             AND SE8M.E8_FILIAL  = SE8.E8_FILIAL "
    cQry += "                             AND SE8M.E8_BANCO   = SE8.E8_BANCO "
    cQry += "                             AND SE8M.E8_AGENCIA = SE8.E8_AGENCIA "
    cQry += "                             AND SE8M.E8_CONTA   = SE8.E8_CONTA "
    cQry += "                             AND SE8M.E8_DTSALAT < '" + cDtIni + "') "

    If !Empty(cFilSel)
        cQry += " AND SE8.E8_FILIAL = '" + xFilial("SE8", cFilSel) + "' "
    EndIf

    cQry += fCondCta(aCta, "SE8.E8_")

    cQry += "  GROUP BY SE8.E8_BANCO, SE8.E8_AGENCIA, SE8.E8_CONTA "

    cQry := ChangeQuery(cQry)

    DbUseArea(.T., "TOPCONN", TcGenQry(, , cQry), cAlias, .F., .T.)

    While !(cAlias)->(EoF())

        aAdd(aRet, {AllTrim((cAlias)->E8_BANCO) + "/" + AllTrim((cAlias)->E8_AGENCIA) + "/" + AllTrim((cAlias)->E8_CONTA),;
                    fNum((cAlias)->SALDO),;
                    fNomeCta((cAlias)->E8_BANCO, (cAlias)->E8_AGENCIA, (cAlias)->E8_CONTA)})

        (cAlias)->(DbSkip())

    EndDo

    (cAlias)->(DbCloseArea())

Return aRet

/*/{Protheus.doc} fApura
Consolida os movimentos em todos os agrupamentos usados pela página.

Cada agrupamento é uma lista de registros { cChave, cDesc, n1, n2, n3, n4 }
mantida por fAcum. O significado de n1..n4 em cada lista:

- R_CUSTO  : n1 valor, n2 quantidade
- R_FAIXAS : n1 quantidade, n2 valor pago, n3 juros/multa
- R_FORNATR: n1 pagamentos em atraso, n2 valor pago, n3 juros/multa, n4 soma de dias x valor
- R_ATRMES : mesmo conteúdo de R_FORNATR, com chave no mês do vencimento real (AAAAMM)
- R_DIAS   : n1 entradas, n2 saídas
- R_NATSAI / R_NATENT / R_BENEF / R_CC: n1 valor, n2 quantidade
- R_CONTAS : n1 entradas, n2 saídas, n3 quantidade, n4 saldo inicial

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aMov, array, Movimentos devolvidos por fCarrega
@param aSld, array, Saldos iniciais devolvidos por fSaldoIni
@return array, Apuração nas posições R_*
/*/
Static Function fApura(aMov as array, aSld as array) as array

    Local aRes   := Array(R_ATRIDX) as array
    Local aM     := {} as array
    Local nI     := 0 as numeric
    Local nFx    := 0 as numeric
    Local nEnt   := 0 as numeric
    Local nSai   := 0 as numeric
    Local lSaida := .F. as logical

    aRes[R_ENT]      := 0
    aRes[R_SAI]      := 0
    aRes[R_QTD]      := Len(aMov)
    aRes[R_CUSTO]    := {}
    aRes[R_FORNATR]  := {}
    aRes[R_DIAS]     := {}
    aRes[R_NATSAI]   := {}
    aRes[R_NATENT]   := {}
    aRes[R_CONTAS]   := {}
    aRes[R_BENEF]    := {}
    aRes[R_CC]       := {}
    aRes[R_ALERTAS]  := {}
    aRes[R_SEMNAT]   := {}
    aRes[R_JUROSTIT] := 0
    aRes[R_PAGTIT]   := 0
    aRes[R_PAGATR]   := 0
    aRes[R_VLATR]    := 0
    aRes[R_DIASPOND] := 0
    aRes[R_VLCUSTO]  := 0
    aRes[R_ATRMES]   := {}
    aRes[R_ATRIDX]   := {}

    aRes[R_FAIXAS] := {{"1", "Antecipado"         , 0, 0, 0, 0},;
                       {"2", "No vencimento"      , 0, 0, 0, 0},;
                       {"3", "1 a 5 dias"         , 0, 0, 0, 0},;
                       {"4", "6 a 15 dias"        , 0, 0, 0, 0},;
                       {"5", "16 a 30 dias"       , 0, 0, 0, 0},;
                       {"6", "Acima de 30 dias"   , 0, 0, 0, 0}}

    //Contas com saldo inicial entram mesmo sem movimento no período
    For nI := 1 To Len(aSld)
        fAcum(aRes[R_CONTAS], aSld[nI][1], aSld[nI][3], 0, 0, 0, aSld[nI][2])
    Next

    For nI := 1 To Len(aMov)

        aM     := aMov[nI]
        lSaida := aM[M_RECPAG] == "P"
        nEnt   := 0
        nSai   := 0

        If lSaida
            nSai := aM[M_VALOR]
        Else
            nEnt := aM[M_VALOR]
        EndIf

        aRes[R_ENT] += nEnt
        aRes[R_SAI] += nSai

        fAcum(aRes[R_DIAS]  , aM[M_DATA] , "", nEnt, nSai, 0, 0)
        fAcum(aRes[R_CONTAS], aM[M_CONTA], aM[M_NOMECTA], nEnt, nSai, 1, 0)

        If lSaida

            fAcum(aRes[R_NATSAI], aM[M_NATUREZ], aM[M_DESCNAT], nSai, 1, 0, 0)
            fAcum(aRes[R_BENEF] , aM[M_BENEF]  , ""            , nSai, 1, 0, 0)
            fAcum(aRes[R_CC]    , aM[M_CC]     , aM[M_NOMECC]  , nSai, 1, 0, 0)

            If Empty(aM[M_NATUREZ])
                aAdd(aRes[R_SEMNAT], nI)
            EndIf

        Else
            fAcum(aRes[R_NATENT], aM[M_NATUREZ], aM[M_DESCNAT], nEnt, 1, 0, 0)
        EndIf

        //Custo financeiro e alerta de natureza fora do padrão
        If !Empty(aM[M_CATCUSTO])

            fAcum(aRes[R_CUSTO], aM[M_CATCUSTO], aM[M_CATCUSTO], aM[M_VLCUSTO], 1, 0, 0)
            aRes[R_VLCUSTO] += aM[M_VLCUSTO]

            If !(aM[M_CATCUSTO] == CAT_TITULO) .And. !fNatFin(aM[M_DESCNAT])
                aAdd(aRes[R_ALERTAS], nI)
            EndIf

        EndIf

        //Pontualidade: só pagamentos (não estornos) com vencimento localizado
        If lSaida .And. aM[M_TIPODOC] != "ES" .And. aM[M_TEMVENC]

            aRes[R_PAGTIT]   += 1
            aRes[R_JUROSTIT] += aM[M_JUROS]

            nFx := fFaixa(aM[M_DIAS])

            aRes[R_FAIXAS][nFx][3] += 1
            aRes[R_FAIXAS][nFx][4] += nSai
            aRes[R_FAIXAS][nFx][5] += aM[M_JUROS]

            If aM[M_DIAS] > 0
                aRes[R_PAGATR]   += 1
                aRes[R_VLATR]    += nSai
                aRes[R_DIASPOND] += aM[M_DIAS] * nSai
                fAcum(aRes[R_FORNATR], aM[M_BENEF], "", 1, nSai, aM[M_JUROS], aM[M_DIAS] * nSai)
                fAcum(aRes[R_ATRMES] , Left(aM[M_VENCTO], 6), "", 1, nSai, aM[M_JUROS], aM[M_DIAS] * nSai)
                aAdd(aRes[R_ATRIDX], nI)
            EndIf

        EndIf

    Next

    aSort(aRes[R_DIAS]   , , , {|x, y| x[1] < y[1]})
    aSort(aRes[R_CONTAS] , , , {|x, y| x[1] < y[1]})
    aSort(aRes[R_CUSTO]  , , , {|x, y| x[3] > y[3]})
    aSort(aRes[R_NATSAI] , , , {|x, y| x[3] > y[3]})
    aSort(aRes[R_NATENT] , , , {|x, y| x[3] > y[3]})
    aSort(aRes[R_BENEF]  , , , {|x, y| x[3] > y[3]})
    aSort(aRes[R_CC]     , , , {|x, y| x[3] > y[3]})
    aSort(aRes[R_FORNATR], , , {|x, y| x[5] > y[5] .Or. (x[5] == y[5] .And. x[4] > y[4])})
    aSort(aRes[R_ATRMES] , , , {|x, y| x[1] < y[1]})

Return aRes

/*/{Protheus.doc} fAcum
Soma valores num registro de uma lista de agrupamento, criando o registro
quando a chave ainda não existe.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aLista, array    , Lista de registros { cChave, cDesc, n1, n2, n3, n4 }
@param cChave, character, Chave do agrupamento
@param cDesc , character, Descrição (gravada na criação, ou se ainda vazia)
@param n1    , numeric  , Valor a somar na posição 3
@param n2    , numeric  , Valor a somar na posição 4
@param n3    , numeric  , Valor a somar na posição 5
@param n4    , numeric  , Valor a somar na posição 6
@return nil
/*/
Static Function fAcum(aLista as array, cChave as character, cDesc as character,;
                      n1 as numeric, n2 as numeric, n3 as numeric, n4 as numeric)

    Local nPos := 0 as numeric

    nPos := aScan(aLista, {|x| x[1] == cChave})

    If nPos == 0
        aAdd(aLista, {cChave, cDesc, 0, 0, 0, 0})
        nPos := Len(aLista)
    ElseIf Empty(aLista[nPos][2])
        aLista[nPos][2] := cDesc
    EndIf

    aLista[nPos][3] += n1
    aLista[nPos][4] += n2
    aLista[nPos][5] += n3
    aLista[nPos][6] += n4

Return

/*/{Protheus.doc} fFaixa
Faixa de pontualidade de um pagamento.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nDias, numeric, Data da baixa menos vencimento real, em dias
@return numeric, Índice da faixa (1 a 6) em R_FAIXAS
/*/
Static Function fFaixa(nDias as numeric) as numeric

    Local nRet := 6 as numeric

    If nDias < 0
        nRet := 1
    ElseIf nDias == 0
        nRet := 2
    ElseIf nDias <= 5
        nRet := 3
    ElseIf nDias <= 15
        nRet := 4
    ElseIf nDias <= 30
        nRet := 5
    EndIf

Return nRet

/*/{Protheus.doc} fNatFin
Indica se a descrição da natureza é de despesa financeira. Usada para apontar
custo financeiro lançado em natureza de outra finalidade.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cDescNat, character, Descrição da natureza
@return logical, .T. quando a natureza parece financeira
/*/
Static Function fNatFin(cDescNat as character) as logical

    Local cN   := "" as character
    Local lRet := .F. as logical

    cN := Upper(AllTrim(cDescNat))

    If "JURO" $ cN .Or. "BANC" $ cN .Or. "IOF" $ cN .Or. "TARIF" $ cN .Or. "DESC" $ cN .Or. "FINANC" $ cN .Or. "MULTA" $ cN
        lRet := .T.
    EndIf

Return lRet

/*/{Protheus.doc} fHtml
Monta o documento HTML completo do painel.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aMov   , array, Movimentos do período
@param aRes   , array, Apuração do período
@param aResAnt, array, Apuração do período anterior
@param aSld   , array, Saldos iniciais por conta
@param aPerAnt, array, { dIniAnterior, dFimAnterior }
@return character, Documento HTML completo
/*/
Static Function fHtml(aMov as array, aRes as array, aResAnt as array, aSld as array, aPerAnt as array) as character

    Local cHtml   := "" as character
    Local cSubAnt := "" as character
    Local cSubAtr := "" as character
    Local nSldIni := 0 as numeric
    Local nResult := 0 as numeric
    Local nPctCst := 0 as numeric
    Local nPctAtr := 0 as numeric
    Local nAtrMed := 0 as numeric
    Local nI      := 0 as numeric
    Local lFiltro := .F. as logical

    For nI := 1 To Len(aSld)
        nSldIni += aSld[nI][2]
    Next

    lFiltro := fFiltroMov()
    nResult := aRes[R_ENT] - aRes[R_SAI]

    If aRes[R_SAI] > 0
        nPctCst := aRes[R_VLCUSTO] / aRes[R_SAI] * 100
    EndIf

    If aRes[R_PAGTIT] > 0
        nPctAtr := aRes[R_PAGATR] / aRes[R_PAGTIT] * 100
    EndIf

    If aRes[R_VLATR] > 0
        nAtrMed := aRes[R_DIASPOND] / aRes[R_VLATR]
    EndIf

    cSubAnt := "Per&iacute;odo anterior: " + fFmtData(DToS(aPerAnt[1])) + " a " + fFmtData(DToS(aPerAnt[2]))

    cHtml += fHtmlOpen()

    If aRes[R_QTD] == 0

        cHtml += "<div class='card'><div class='empty'><b>Nenhum movimento encontrado</b>"
        cHtml += "N&atilde;o h&aacute; movimenta&ccedil;&atilde;o banc&aacute;ria para a filial, a conta e o per&iacute;odo escolhidos.</div></div>"

    Else

        //Indicadores
        cHtml += "<div class='kpis'>"
        cHtml += fKpi("Entradas", fFmtVlr(aRes[R_ENT]), " pos", fDelta(aRes[R_ENT], aResAnt[R_ENT], .F.))
        cHtml += fKpi("Sa&iacute;das", fFmtVlr(aRes[R_SAI]), " neg", fDelta(aRes[R_SAI], aResAnt[R_SAI], .T.))
        cHtml += fKpi("Resultado do per&iacute;odo", fFmtVlr(nResult), fClsVlr(nResult),;
                      "Anterior: " + fFmtVlr(aResAnt[R_ENT] - aResAnt[R_SAI]))

        If lFiltro
            cHtml += fKpi("Saldo final", "-", "", "N&atilde;o se aplica com filtro de natureza ou centro de custo")
        Else
            cHtml += fKpi("Saldo final (SE8 + movimento)", fFmtVlr(nSldIni + nResult), fClsVlr(nSldIni + nResult),;
                          "Saldo inicial: " + fFmtVlr(nSldIni))
        EndIf

        cHtml += fKpi("Custo financeiro", fFmtVlr(aRes[R_VLCUSTO]), " neg",;
                      fFmtPct(nPctCst) + " das sa&iacute;das &middot; " + fDelta(aRes[R_VLCUSTO], aResAnt[R_VLCUSTO], .T.))
        cHtml += fKpi("Juros e multas em t&iacute;tulos", fFmtVlr(aRes[R_JUROSTIT]), "",;
                      fDelta(aRes[R_JUROSTIT], aResAnt[R_JUROSTIT], .T.))
        cSubAtr := cValToChar(aRes[R_PAGATR]) + " de " + cValToChar(aRes[R_PAGTIT]) + " t&iacute;tulos &middot; " + fFmtVlr(aRes[R_VLATR])

        If Empty(aRes[R_ATRMES])
            cHtml += fKpi("Pagamentos em atraso", fFmtPct(nPctAtr), fClsAlerta(nPctAtr > 10), cSubAtr)
        Else
            cHtml += fKpiDet("Pagamentos em atraso", fFmtPct(nPctAtr), fClsAlerta(nPctAtr > 10), cSubAtr,;
                             "Ver por m&ecirc;s de vencimento", fModalAtr(aMov, aRes))
        EndIf
        cHtml += fKpi("Atraso m&eacute;dio (ponderado)", AllTrim(Transform(nAtrMed, "@E 9,999.9")) + " dias", "",;
                      "Pelos valores pagos em atraso")
        cHtml += "</div>"

        If lFiltro
            cHtml += "<div class='s note'>" + cSubAnt + ". Com filtro de natureza ou centro de custo, os saldos banc&aacute;rios n&atilde;o se aplicam: "
            cHtml += "o fluxo di&aacute;rio acumula s&oacute; o resultado do per&iacute;odo.</div>"
        Else
            cHtml += "<div class='s note'>" + cSubAnt + ". Saldo inicial lido do SE8 (saldos banc&aacute;rios): confira se o rec&aacute;lculo (FINA210) est&aacute; em dia.</div>"
        EndIf

        cHtml += "<div class='grid2'>"
        cHtml += fSecCusto(aRes)
        cHtml += fSecPontual(aRes)
        cHtml += "</div>"

        cHtml += fSecFornAtr(aRes)
        cHtml += fSecFluxo(aRes, nSldIni, lFiltro)
        cHtml += fSecContas(aRes, lFiltro)

        cHtml += "<div class='grid2'>"
        cHtml += fSecLista("Sa&iacute;das por natureza", aRes[R_NATSAI], aRes[R_SAI], .T., .T., " neg")
        cHtml += fSecLista("Entradas por natureza", aRes[R_NATENT], aRes[R_ENT], .T., .T., " pos")
        cHtml += "</div>"

        cHtml += "<div class='grid2'>"
        cHtml += fSecLista("Maiores benefici&aacute;rios (sa&iacute;das)", aRes[R_BENEF], aRes[R_SAI], .F., .T., " neg")
        cHtml += fSecLista("Sa&iacute;das por centro de custo", aRes[R_CC], aRes[R_SAI], .T., .T., " neg")
        cHtml += "</div>"

        cHtml += fSecAlertas(aMov, aRes)
        cHtml += fSecDetalhe(aMov)

    EndIf

    cHtml += fHtmlClose()

Return cHtml

/*/{Protheus.doc} fSecCusto
Seção do custo financeiro por categoria.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aRes, array, Apuração do período
@return character, HTML da seção
/*/
Static Function fSecCusto(aRes as array) as character

    Local cHtml := "" as character
    Local nMax  := 0 as numeric
    Local nI    := 0 as numeric
    Local aC    := {} as array

    cHtml += "<div class='card'><div class='ct'>Custo financeiro por origem"
    cHtml += "<span class='ctv neg'>" + fFmtVlr(aRes[R_VLCUSTO]) + "</span></div>"

    If Empty(aRes[R_CUSTO])
        cHtml += "<div class='empty'><b>Nenhum custo financeiro identificado</b></div>"
    Else

        nMax := aRes[R_CUSTO][1][3]

        cHtml += "<table class='tb'><thead><tr><th>Origem</th><th class='r'>Lan&ccedil;.</th>"
        cHtml += "<th class='bcol'></th><th class='r'>Valor</th><th class='r'>%</th></tr></thead><tbody>"

        For nI := 1 To Len(aRes[R_CUSTO])
            aC := aRes[R_CUSTO][nI]
            cHtml += "<tr><td>" + aC[2] + "</td><td class='r'>" + cValToChar(aC[4]) + "</td>"
            cHtml += "<td class='bcol'>" + fBarra(aC[3], nMax, "neg") + "</td>"
            cHtml += "<td class='r'>" + fFmtVlr(aC[3]) + "</td>"
            cHtml += "<td class='r'>" + fFmtPct(fPct(aC[3], aRes[R_VLCUSTO])) + "</td></tr>"
        Next

        cHtml += "</tbody></table>"
        cHtml += "<div class='hint'>Juros e multas das baixas v&ecirc;m de E5_VLJUROS/E5_VLMULTA. "
        cHtml += "Os demais s&atilde;o reconhecidos pelo hist&oacute;rico do movimento banc&aacute;rio.</div>"

    EndIf

    cHtml += "</div>"

Return cHtml

/*/{Protheus.doc} fSecPontual
Seção de pontualidade dos pagamentos por faixa de atraso.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aRes, array, Apuração do período
@return character, HTML da seção
/*/
Static Function fSecPontual(aRes as array) as character

    Local cHtml := "" as character
    Local cCls  := "" as character
    Local nMax  := 0 as numeric
    Local nTot  := 0 as numeric
    Local nI    := 0 as numeric
    Local aF    := {} as array

    For nI := 1 To Len(aRes[R_FAIXAS])
        nTot += aRes[R_FAIXAS][nI][4]
        nMax := Max(nMax, aRes[R_FAIXAS][nI][4])
    Next

    cHtml += "<div class='card'><div class='ct'>Pontualidade dos pagamentos"
    cHtml += "<span class='ctv'>" + cValToChar(aRes[R_PAGTIT]) + " t&iacute;tulos</span></div>"

    If aRes[R_PAGTIT] == 0
        cHtml += "<div class='empty'><b>Nenhum pagamento de t&iacute;tulo com vencimento localizado</b></div>"
    Else

        cHtml += "<table class='tb'><thead><tr><th>Baixa x vencimento real</th><th class='r'>T&iacute;tulos</th>"
        cHtml += "<th class='bcol'></th><th class='r'>Valor pago</th><th class='r'>Juros/multa</th></tr></thead><tbody>"

        For nI := 1 To Len(aRes[R_FAIXAS])

            aF := aRes[R_FAIXAS][nI]

            If nI <= 2
                cCls := "pos"
            ElseIf nI == 3
                cCls := "warn"
            Else
                cCls := "neg"
            EndIf

            cHtml += "<tr><td>" + aF[2] + "</td><td class='r'>" + cValToChar(aF[3]) + "</td>"
            cHtml += "<td class='bcol'>" + fBarra(aF[4], nMax, cCls) + "</td>"
            cHtml += "<td class='r'>" + fFmtVlr(aF[4]) + "</td>"
            cHtml += "<td class='r" + fClsJur(aF[5]) + "'>" + fFmtVlr(aF[5]) + "</td></tr>"

        Next

        cHtml += "</tbody></table>"
        cHtml += "<div class='hint'>Data da baixa (E5_DATA) contra o vencimento real do t&iacute;tulo (E2_VENCREA). "
        cHtml += "Valor pago no per&iacute;odo: " + fFmtVlr(nTot) + ".</div>"

    EndIf

    cHtml += "</div>"

Return cHtml

/*/{Protheus.doc} fSecFornAtr
Seção dos fornecedores com pagamentos em atraso, ordenados pelos juros pagos.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aRes, array, Apuração do período
@return character, HTML da seção
/*/
Static Function fSecFornAtr(aRes as array) as character

    Local cHtml := "" as character
    Local nI    := 0 as numeric
    Local nLim  := 0 as numeric
    Local nMed  := 0 as numeric
    Local aF    := {} as array

    If Empty(aRes[R_FORNATR])
        Return ""
    EndIf

    nLim := Min(15, Len(aRes[R_FORNATR]))

    cHtml += "<div class='card'><div class='ct'>Fornecedores pagos em atraso"
    cHtml += "<span class='ctv'>" + cValToChar(Len(aRes[R_FORNATR])) + " benefici&aacute;rio(s)</span></div>"

    cHtml += "<table class='tb'><thead><tr><th>Benefici&aacute;rio</th><th class='r'>Pagamentos em atraso</th>"
    cHtml += "<th class='r'>Valor pago</th><th class='r'>Atraso m&eacute;dio</th><th class='r'>Juros/multa pagos</th></tr></thead><tbody>"

    For nI := 1 To nLim

        aF   := aRes[R_FORNATR][nI]
        nMed := 0

        If aF[4] > 0
            nMed := aF[6] / aF[4]
        EndIf

        cHtml += "<tr><td>" + fEscVazio(aF[1], "(sem benefici&aacute;rio)") + "</td>"
        cHtml += "<td class='r'>" + cValToChar(aF[3]) + "</td>"
        cHtml += "<td class='r'>" + fFmtVlr(aF[4]) + "</td>"
        cHtml += "<td class='r'>" + AllTrim(Transform(nMed, "@E 9,999.9")) + " dias</td>"
        cHtml += "<td class='r" + fClsJur(aF[5]) + "'>" + fFmtVlr(aF[5]) + "</td></tr>"

    Next

    cHtml += "</tbody></table>"

    If Len(aRes[R_FORNATR]) > nLim
        cHtml += "<div class='hint'>Exibindo os " + cValToChar(nLim) + " primeiros. A lista completa est&aacute; no detalhamento e na exporta&ccedil;&atilde;o para Excel.</div>"
    EndIf

    cHtml += "</div>"

Return cHtml

/*/{Protheus.doc} fModalAtr
Janela dos pagamentos em atraso agrupados pelo mês do vencimento real.
Entra como conteúdo do cartão de fKpiDet.

O indicador conta as baixas feitas no período, mas o título pode ter vencido
meses antes. A janela separa o atraso por mês de vencimento e lista os
títulos de cada mês, para mostrar quanto do atraso é do período e quanto é
pendência antiga quitada agora.

@type  Static Function
@author Lucas - BMTEC
@since 29/10/2026
@param aMov, array, Movimentos do período
@param aRes, array, Apuração do período
@return character, HTML da janela, vazio quando não há pagamento em atraso
/*/
Static Function fModalAtr(aMov as array, aRes as array) as character

    Local cHtml := "" as character
    Local cMes  := "" as character
    Local cIni  := "" as character
    Local cFim  := "" as character
    Local cTag  := "" as character
    Local nMax  := 0 as numeric
    Local nMed  := 0 as numeric
    Local nQtd  := 0 as numeric
    Local nVlr  := 0 as numeric
    Local nJur  := 0 as numeric
    Local nI    := 0 as numeric
    Local nJ    := 0 as numeric
    Local aF    := {} as array
    Local aM    := {} as array

    If Empty(aRes[R_ATRMES])
        Return ""
    EndIf

    cIni := Left(DToS(dCboDtDe), 6)
    cFim := Left(DToS(dCboDtAte), 6)

    For nI := 1 To Len(aRes[R_ATRMES])
        nMax := Max(nMax, aRes[R_ATRMES][nI][4])
    Next

    cHtml += "<div class='modal'><div class='mbox'><div class='ct'>Pagamentos em atraso por m&ecirc;s de vencimento</div>"
    cHtml += "<div class='mbody'>"

    //Resumo por mês
    cHtml += "<table class='tb'><thead><tr><th>M&ecirc;s do vencimento real</th><th class='r'>T&iacute;tulos</th>"
    cHtml += "<th class='bcol'></th><th class='r'>Valor pago</th><th class='r'>Atraso m&eacute;dio</th>"
    cHtml += "<th class='r'>Juros/multa</th></tr></thead><tbody>"

    For nI := 1 To Len(aRes[R_ATRMES])

        aF   := aRes[R_ATRMES][nI]
        nMed := 0
        cTag := ""

        If aF[4] > 0
            nMed := aF[6] / aF[4]
        EndIf

        If aF[1] >= cIni .And. aF[1] <= cFim
            cTag := " <span class='tag'>no per&iacute;odo</span>"
        EndIf

        nQtd += aF[3]
        nVlr += aF[4]
        nJur += aF[5]

        cHtml += "<tr><td class='nw'>" + fFmtMes(aF[1]) + cTag + "</td>"
        cHtml += "<td class='r'>" + cValToChar(aF[3]) + "</td>"
        cHtml += "<td class='bcol'>" + fBarra(aF[4], nMax, "neg") + "</td>"
        cHtml += "<td class='r'>" + fFmtVlr(aF[4]) + "</td>"
        cHtml += "<td class='r'>" + AllTrim(Transform(nMed, "@E 9,999.9")) + " dias</td>"
        cHtml += "<td class='r" + fClsJur(aF[5]) + "'>" + fFmtVlr(aF[5]) + "</td></tr>"

    Next

    cHtml += "</tbody><tfoot><tr class='b'><td>Total</td><td class='r'>" + cValToChar(nQtd) + "</td><td></td>"
    cHtml += "<td class='r'>" + fFmtVlr(nVlr) + "</td><td></td><td class='r'>" + fFmtVlr(nJur) + "</td></tr></tfoot></table>"

    //Títulos de cada mês
    For nI := 1 To Len(aRes[R_ATRMES])

        aF   := aRes[R_ATRMES][nI]
        cMes := aF[1]

        cHtml += "<details class='sec mdet'><summary class='ct'>" + fFmtMes(cMes)
        cHtml += "<span class='ctv'>" + cValToChar(aF[3]) + " t&iacute;tulo(s) &middot; " + fFmtVlr(aF[4]) + "</span></summary>"
        cHtml += "<div class='body'><table class='tb det'><thead><tr><th>T&iacute;tulo</th><th>Benefici&aacute;rio</th>"
        cHtml += "<th>Venc. real</th><th>Baixa</th><th class='r'>Dias</th><th class='r'>Valor pago</th>"
        cHtml += "<th class='r'>Juros/multa</th></tr></thead><tbody>"

        For nJ := 1 To Len(aRes[R_ATRIDX])

            aM := aMov[aRes[R_ATRIDX][nJ]]

            If Left(aM[M_VENCTO], 6) == cMes
                cHtml += "<tr><td class='nw'>" + fEsc(aM[M_TITULO]) + "</td>"
                cHtml += "<td>" + fEscVazio(aM[M_BENEF], "(sem benefici&aacute;rio)") + "</td>"
                cHtml += "<td>" + fFmtData(aM[M_VENCTO]) + "</td>"
                cHtml += "<td>" + fFmtData(aM[M_DTBAIXA]) + "</td>"
                cHtml += "<td class='r neg b'>" + cValToChar(aM[M_DIAS]) + "</td>"
                cHtml += "<td class='r'>" + fFmtVlr(aM[M_VALOR]) + "</td>"
                cHtml += "<td class='r" + fClsJur(aM[M_JUROS]) + "'>" + fVlrOuVazio(aM[M_JUROS]) + "</td></tr>"
            EndIf

        Next

        cHtml += "</tbody></table></div></details>"

    Next

    cHtml += "</div>"
    cHtml += "<div class='hint'>Baixas do per&iacute;odo pagas depois do vencimento real (E2_VENCREA), agrupadas pelo m&ecirc;s desse vencimento. "
    cHtml += "Meses fora do per&iacute;odo filtrado s&atilde;o t&iacute;tulos antigos quitados agora.</div>"
    cHtml += "</div></div>"

Return cHtml

/*/{Protheus.doc} fFmtMes
Converte um mês de AAAAMM para MM/AAAA.

@type  Static Function
@author Lucas - BMTEC
@since 29/10/2026
@param cMes, character, Mês em AAAAMM
@return character, Mês em MM/AAAA, ou marcador quando vazio
/*/
Static Function fFmtMes(cMes as character) as character

    Local cRet := "(sem vencimento)" as character

    If Len(AllTrim(cMes)) == 6
        cRet := Right(cMes, 2) + "/" + Left(cMes, 4)
    EndIf

Return cRet

/*/{Protheus.doc} fSecFluxo
Seção do fluxo diário com saldo acumulado.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aRes   , array  , Apuração do período
@param nSldIni, numeric, Saldo inicial somado das contas
@param lFiltro, logical, .T. com filtro de natureza ou centro de custo: acumula só o resultado
@return character, HTML da seção
/*/
Static Function fSecFluxo(aRes as array, nSldIni as numeric, lFiltro as logical) as character

    Local cHtml  := "" as character
    Local nMax   := 0 as numeric
    Local nSaldo := 0 as numeric
    Local nRes   := 0 as numeric
    Local nNeg   := 0 as numeric
    Local nI     := 0 as numeric
    Local aD     := {} as array

    For nI := 1 To Len(aRes[R_DIAS])
        nMax := Max(nMax, Max(aRes[R_DIAS][nI][3], aRes[R_DIAS][nI][4]))
    Next

    nSaldo := nSldIni

    cHtml += "<details class='card sec' open><summary class='ct'>Fluxo di&aacute;rio"
    cHtml += "<span class='ctv'>" + cValToChar(Len(aRes[R_DIAS])) + " dia(s) com movimento</span></summary><div class='body'>"

    cHtml += "<table class='tb'><thead><tr><th>Data</th><th class='bcol2'>Entradas x sa&iacute;das</th>"
    cHtml += "<th class='r'>Entradas</th><th class='r'>Sa&iacute;das</th><th class='r'>Resultado do dia</th>"

    If lFiltro
        cHtml += "<th class='r'>Resultado acumulado</th></tr></thead><tbody>"
    Else
        cHtml += "<th class='r'>Saldo acumulado</th></tr></thead><tbody>"
    EndIf

    For nI := 1 To Len(aRes[R_DIAS])

        aD     := aRes[R_DIAS][nI]
        nRes   := aD[3] - aD[4]
        nSaldo += nRes

        If nSaldo < 0
            nNeg += 1
        EndIf

        cHtml += "<tr><td>" + fFmtData(aD[1]) + "</td>"
        cHtml += "<td class='bcol2'>" + fBarra(aD[3], nMax, "pos") + fBarra(aD[4], nMax, "neg") + "</td>"
        cHtml += "<td class='r pos'>" + fFmtVlr(aD[3]) + "</td>"
        cHtml += "<td class='r neg'>" + fFmtVlr(aD[4]) + "</td>"
        cHtml += "<td class='r" + fClsVlr(nRes) + "'>" + fFmtVlr(nRes) + "</td>"
        cHtml += "<td class='r b" + fClsVlr(nSaldo) + "'>" + fFmtVlr(nSaldo) + "</td></tr>"

    Next

    cHtml += "</tbody></table>"

    If nNeg > 0 .And. !lFiltro
        cHtml += "<div class='hint alert'>" + cValToChar(nNeg) + " dia(s) terminaram com saldo consolidado negativo: "
        cHtml += "uso de limite da conta, que gera juros.</div>"
    EndIf

    cHtml += "</div></details>"

Return cHtml

/*/{Protheus.doc} fSecContas
Seção com o resumo por conta bancária.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aRes   , array  , Apuração do período
@param lFiltro, logical, .T. com filtro de natureza ou centro de custo: sem colunas de saldo
@return character, HTML da seção
/*/
Static Function fSecContas(aRes as array, lFiltro as logical) as character

    Local cHtml := "" as character
    Local nI    := 0 as numeric
    Local nFim  := 0 as numeric
    Local aC    := {} as array

    cHtml += "<div class='card'><div class='ct'>Resumo por conta banc&aacute;ria</div>"
    cHtml += "<table class='tb'><thead><tr><th>Banco / Ag&ecirc;ncia / Conta</th><th class='r'>Lan&ccedil;amentos</th>"

    //Sem saldo, a última coluna é o resultado do período (nFim parte de zero)
    If lFiltro
        cHtml += "<th class='r'>Entradas</th><th class='r'>Sa&iacute;das</th><th class='r'>Resultado</th></tr></thead><tbody>"
    Else
        cHtml += "<th class='r'>Saldo inicial</th><th class='r'>Entradas</th><th class='r'>Sa&iacute;das</th>"
        cHtml += "<th class='r'>Saldo final</th></tr></thead><tbody>"
    EndIf

    For nI := 1 To Len(aRes[R_CONTAS])

        aC   := aRes[R_CONTAS][nI]
        nFim := aC[6] + aC[3] - aC[4]

        cHtml += "<tr><td><b>" + fEsc(aC[1]) + "</b> <span class='sub'>" + fEsc(aC[2]) + "</span></td>"
        cHtml += "<td class='r'>" + cValToChar(aC[5]) + "</td>"

        If !lFiltro
            cHtml += "<td class='r" + fClsVlr(aC[6]) + "'>" + fFmtVlr(aC[6]) + "</td>"
        EndIf

        cHtml += "<td class='r pos'>" + fFmtVlr(aC[3]) + "</td>"
        cHtml += "<td class='r neg'>" + fFmtVlr(aC[4]) + "</td>"
        cHtml += "<td class='r b" + fClsVlr(nFim) + "'>" + fFmtVlr(nFim) + "</td></tr>"

    Next

    cHtml += "</tbody></table></div>"

Return cHtml

/*/{Protheus.doc} fSecLista
Seção genérica de ranking com barra, percentual e percentual acumulado.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cTitulo, character, Título da seção (já com entidades HTML)
@param aLista , array    , Registros { cChave, cDesc, nValor, nQtd, , }
@param nTotal , numeric  , Total para o cálculo do percentual
@param lCodigo, logical  , .T. exibe o código antes da descrição
@param lAcum  , logical  , .T. exibe o percentual acumulado
@param cCls   , character, Classe de cor da barra (" pos" ou " neg")
@return character, HTML da seção
/*/
Static Function fSecLista(cTitulo as character, aLista as array, nTotal as numeric, lCodigo as logical,;
                          lAcum as logical, cCls as character) as character

    Local cHtml := "" as character
    Local cNome := "" as character
    Local nMax  := 0 as numeric
    Local nAcum := 0 as numeric
    Local nI    := 0 as numeric
    Local aL    := {} as array

    If !Empty(aLista)
        nMax := aLista[1][3]
    EndIf

    cHtml += "<details class='card sec' open><summary class='ct'>" + cTitulo
    cHtml += "<span class='ctv'>" + cValToChar(Len(aLista)) + " item(ns)</span></summary><div class='body scroll'>"

    cHtml += "<table class='tb'><thead><tr><th>Descri&ccedil;&atilde;o</th><th class='r'>Qtd.</th><th class='bcol'></th>"
    cHtml += "<th class='r'>Valor</th><th class='r'>%</th>"

    If lAcum
        cHtml += "<th class='r'>% acum.</th>"
    EndIf

    cHtml += "</tr></thead><tbody>"

    For nI := 1 To Len(aLista)

        aL    := aLista[nI]
        nAcum += aL[3]

        If lCodigo
            cNome := "<b>" + fEscVazio(aL[1], "(vazio)") + "</b> <span class='sub'>" + fEsc(aL[2]) + "</span>"
        Else
            cNome := fEscVazio(aL[1], "(sem benefici&aacute;rio)")
        EndIf

        cHtml += "<tr><td>" + cNome + "</td><td class='r'>" + cValToChar(aL[4]) + "</td>"
        cHtml += "<td class='bcol'>" + fBarra(aL[3], nMax, AllTrim(cCls)) + "</td>"
        cHtml += "<td class='r'>" + fFmtVlr(aL[3]) + "</td>"
        cHtml += "<td class='r'>" + fFmtPct(fPct(aL[3], nTotal)) + "</td>"

        If lAcum
            cHtml += "<td class='r sub'>" + fFmtPct(fPct(nAcum, nTotal)) + "</td>"
        EndIf

        cHtml += "</tr>"

    Next

    cHtml += "</tbody></table></div></details>"

Return cHtml

/*/{Protheus.doc} fSecAlertas
Seção de alertas de qualidade de cadastro: custo financeiro lançado em
natureza que não é financeira, e saídas sem natureza.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aMov, array, Movimentos do período
@param aRes, array, Apuração do período
@return character, HTML da seção, vazio quando não há alerta
/*/
Static Function fSecAlertas(aMov as array, aRes as array) as character

    Local cHtml := "" as character
    Local nI    := 0 as numeric
    Local nTot  := 0 as numeric
    Local aM    := {} as array

    nTot := Len(aRes[R_ALERTAS]) + Len(aRes[R_SEMNAT])

    If nTot == 0
        Return ""
    EndIf

    cHtml += "<details class='card sec alertbox'><summary class='ct'>Alertas de classifica&ccedil;&atilde;o"
    cHtml += "<span class='ctv neg'>" + cValToChar(nTot) + " lan&ccedil;amento(s)</span></summary><div class='body'>"

    cHtml += "<div class='hint'>Custo financeiro em natureza que n&atilde;o &eacute; financeira distorce o resultado por natureza "
    cHtml += "e a contabilidade. Corrija a natureza na origem do lan&ccedil;amento.</div>"

    cHtml += "<table class='tb'><thead><tr><th>Data</th><th>Hist&oacute;rico</th><th>Natureza atual</th>"
    cHtml += "<th>Problema</th><th class='r'>Valor</th></tr></thead><tbody>"

    For nI := 1 To Len(aRes[R_ALERTAS])
        aM := aMov[aRes[R_ALERTAS][nI]]
        cHtml += "<tr><td>" + fFmtData(aM[M_DATA]) + "</td><td>" + fEsc(aM[M_HIST]) + "</td>"
        cHtml += "<td>" + fEsc(aM[M_NATUREZ]) + " <span class='sub'>" + fEsc(aM[M_DESCNAT]) + "</span></td>"
        cHtml += "<td>" + aM[M_CATCUSTO] + " em natureza n&atilde;o financeira</td>"
        cHtml += "<td class='r neg'>" + fFmtVlr(aM[M_VALOR]) + "</td></tr>"
    Next

    For nI := 1 To Len(aRes[R_SEMNAT])
        aM := aMov[aRes[R_SEMNAT][nI]]
        cHtml += "<tr><td>" + fFmtData(aM[M_DATA]) + "</td><td>" + fEsc(aM[M_HIST]) + "</td>"
        cHtml += "<td>-</td><td>Sa&iacute;da sem natureza</td>"
        cHtml += "<td class='r neg'>" + fFmtVlr(aM[M_VALOR]) + "</td></tr>"
    Next

    cHtml += "</tbody></table></div></details>"

Return cHtml

/*/{Protheus.doc} fSecDetalhe
Seção do detalhamento movimento a movimento.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param aMov, array, Movimentos do período
@return character, HTML da seção
/*/
Static Function fSecDetalhe(aMov as array) as character

    Local cHtml  := "" as character
    Local cDias  := "" as character
    Local cBenef := "" as character
    Local nI     := 0 as numeric
    Local aM     := {} as array

    cHtml += "<details class='card sec'><summary class='ct'>Detalhamento dos movimentos"
    cHtml += "<span class='ctv'>" + cValToChar(Len(aMov)) + " lan&ccedil;amento(s)</span></summary><div class='body'>"

    cHtml += "<div class='scrollx'><table class='tb det'><thead><tr>"
    cHtml += "<th>Data</th><th>Conta</th><th>Hist&oacute;rico</th><th>Documento</th><th>T&iacute;tulo</th>"
    cHtml += "<th>Benefici&aacute;rio</th><th>Natureza</th><th>C. Custo</th>"
    cHtml += "<th class='r'>Entrada</th><th class='r'>Sa&iacute;da</th>"
    cHtml += "<th>Vencimento</th><th>Venc. real</th><th class='r'>Valor original</th><th class='r'>Juros/multa</th>"
    cHtml += "<th class='r'>Desconto</th><th class='r'>Dias</th><th>Custo financeiro</th><th>Conc.</th>"
    cHtml += "</tr></thead><tbody>"

    For nI := 1 To Len(aMov)

        aM    := aMov[nI]
        cDias := ""

        If aM[M_TEMVENC]
            cDias := cValToChar(aM[M_DIAS])
        EndIf

        cBenef := fEsc(aM[M_BENEF])

        If !Empty(aM[M_CLIFOR])
            cBenef += " <span class='sub'>" + fEsc(aM[M_CLIFOR]) + "</span>"
        EndIf

        cHtml += "<tr>"
        cHtml += "<td>" + fFmtData(aM[M_DATA]) + "</td>"
        cHtml += "<td class='nw'>" + fEsc(aM[M_CONTA]) + "</td>"
        cHtml += "<td>" + fEsc(aM[M_HIST]) + "</td>"
        cHtml += "<td>" + fEsc(aM[M_DOC]) + "</td>"
        cHtml += "<td class='nw'>" + fEsc(aM[M_TITULO]) + "</td>"
        cHtml += "<td>" + cBenef + "</td>"
        cHtml += "<td>" + fEsc(aM[M_NATUREZ]) + " <span class='sub'>" + fEsc(aM[M_DESCNAT]) + "</span></td>"
        cHtml += "<td>" + fEsc(aM[M_CC]) + "</td>"

        If aM[M_RECPAG] == "P"
            cHtml += "<td class='r'></td><td class='r neg'>" + fFmtVlr(aM[M_VALOR]) + "</td>"
        Else
            cHtml += "<td class='r pos'>" + fFmtVlr(aM[M_VALOR]) + "</td><td class='r'></td>"
        EndIf

        cHtml += "<td>" + fFmtData(aM[M_VENCORI]) + "</td>"
        cHtml += "<td>" + fFmtData(aM[M_VENCTO]) + "</td>"
        cHtml += "<td class='r'>" + fVlrOuVazio(aM[M_VLORIG]) + "</td>"
        cHtml += "<td class='r" + fClsJur(aM[M_JUROS]) + "'>" + fVlrOuVazio(aM[M_JUROS]) + "</td>"
        cHtml += "<td class='r'>" + fVlrOuVazio(aM[M_DESCONTO]) + "</td>"
        cHtml += "<td class='r" + fClsAlerta(aM[M_TEMVENC] .And. aM[M_DIAS] > 0) + "'>" + cDias + "</td>"
        cHtml += "<td>" + aM[M_CATCUSTO] + "</td>"

        If aM[M_CONC]
            cHtml += "<td class='c'>x</td>"
        Else
            cHtml += "<td class='c'></td>"
        EndIf

        cHtml += "</tr>"

    Next

    cHtml += "</tbody></table></div></div></details>"

Return cHtml

/*/{Protheus.doc} fBarra
Barra horizontal proporcional, desenhada só com CSS.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric  , Valor da barra
@param nMax, numeric  , Valor que corresponde a 100% da largura
@param cCls, character, Classe de cor (pos, neg, warn)
@return character, HTML da barra
/*/
Static Function fBarra(nVal as numeric, nMax as numeric, cCls as character) as character

    Local nPct := 0 as numeric

    If nMax > 0
        nPct := Round(Max(nVal, 0) / nMax * 100, 1)
    EndIf

Return "<div class='bar " + cCls + "'><i style='width:" + cValToChar(nPct) + "%'></i></div>"

/*/{Protheus.doc} fKpi
Cartão de indicador.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cLabel, character, Rótulo (já com entidades HTML)
@param cValor, character, Valor formatado
@param cCls  , character, Classe adicional do valor (" pos", " neg", " warn" ou vazio)
@param cSub  , character, Linha complementar abaixo do valor
@return character, HTML do cartão
/*/
Static Function fKpi(cLabel as character, cValor as character, cCls as character, cSub as character) as character

    Local cHtml := "" as character

    cHtml += "<div class='kpi'><span class='k-lbl'>" + cLabel + "</span>"
    cHtml += "<b class='k-val" + cCls + "'>" + cValor + "</b>"
    cHtml += "<span class='k-sub'>" + cSub + "</span></div>"

Return cHtml

/*/{Protheus.doc} fKpiDet
Cartão de indicador que abre uma janela de detalhe ao ser clicado.

O TWebEngine alimentado por SetHtml não executa JavaScript, então a janela
é o conteúdo de um <details>: o clique no cartão (summary) abre, e o x,
que também fica dentro do summary e flutua sobre a janela, fecha.

@type  Static Function
@author Lucas - BMTEC
@since 29/10/2026
@param cLabel   , character, Rótulo (já com entidades HTML)
@param cValor   , character, Valor formatado
@param cCls     , character, Classe adicional do valor (" pos", " neg", " warn" ou vazio)
@param cSub     , character, Linha complementar abaixo do valor
@param cLink    , character, Texto do link de abertura
@param cConteudo, character, HTML da janela (elemento com a classe modal)
@return character, HTML do cartão
/*/
Static Function fKpiDet(cLabel as character, cValor as character, cCls as character, cSub as character,;
                        cLink as character, cConteudo as character) as character

    Local cHtml := "" as character

    cHtml += "<details class='kpi kdet'><summary>"
    cHtml += "<span class='k-lbl'>" + cLabel + "</span>"
    cHtml += "<b class='k-val" + cCls + "'>" + cValor + "</b>"
    cHtml += "<span class='k-sub'>" + cSub + "</span>"
    cHtml += "<span class='k-lnk'>" + cLink + " &rsaquo;</span>"
    cHtml += "<span class='mx' title='Fechar'>&times;</span>"
    cHtml += "</summary>" + cConteudo + "</details>"

Return cHtml

/*/{Protheus.doc} fDelta
Variação percentual contra o período anterior, com cor de acordo com o
sentido: para saídas e custos, subir é ruim.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nAtu   , numeric, Valor do período
@param nAnt   , numeric, Valor do período anterior
@param lInverso, logical, .T. quando aumento é desfavorável
@return character, HTML da variação
/*/
Static Function fDelta(nAtu as numeric, nAnt as numeric, lInverso as logical) as character

    Local cRet  := "" as character
    Local cSin  := "" as character
    Local cCls  := "" as character
    Local nVar  := 0 as numeric

    If nAnt == 0
        Return "sem base no per&iacute;odo anterior"
    EndIf

    nVar := (nAtu - nAnt) / Abs(nAnt) * 100

    If nVar > 0
        cSin := "+"
    EndIf

    If (nVar > 0 .And. !lInverso) .Or. (nVar < 0 .And. lInverso)
        cCls := "pos"
    ElseIf nVar <> 0
        cCls := "neg"
    EndIf

    cRet := "<span class='" + cCls + "'>" + cSin + AllTrim(Transform(nVar, "@E 99,999.9")) + "%</span> vs anterior"

Return cRet

/*/{Protheus.doc} fHtmlOpen
Abertura da página: head, CSS embutido e barra de ações.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, HTML de abertura
/*/
Static Function fHtmlOpen() as character

    Local cHtml := "" as character

    //windows-1252 porque as descrições vêm do banco na codificação do
    //Protheus e são interpoladas sem conversão. Os textos fixos usam
    //entidade HTML e ficam corretos em qualquer codificação
    cHtml += "<!DOCTYPE html><html lang='pt-BR'><head>"
    cHtml += "<meta charset='windows-1252'>"
    cHtml += "<meta name='viewport' content='width=device-width, initial-scale=1'>"
    cHtml += "<title>Painel de Movimenta&ccedil;&atilde;o Banc&aacute;ria</title>"
    cHtml += "<style>" + fCss() + "</style>"
    cHtml += "</head><body><div class='wrap'>"

    cHtml += "<div class='head'>"
    cHtml += "<div><div class='t'>Painel de Movimenta&ccedil;&atilde;o Banc&aacute;ria</div>"
    cHtml += "<div class='s'>Empresa " + cEmpAnt + " &nbsp;|&nbsp; " + fEsc(cCboFil) + " &nbsp;|&nbsp; " + fEsc(cTxtCta) + fTxtFiltro(" &nbsp;|&nbsp; ", .T.)
    cHtml += " &nbsp;|&nbsp; Per&iacute;odo de " + fFmtData(DToS(dCboDtDe)) + " a " + fFmtData(DToS(dCboDtAte)) + "</div></div>"
    cHtml += "<div class='tools'>"
    cHtml += "<button onclick=" + Chr(34) + "window.print()" + Chr(34) + ">Imprimir</button>"
    cHtml += "</div></div>"

Return cHtml

/*/{Protheus.doc} fHtmlClose
Fechamento da página, com o rodapé de geração.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, HTML de fechamento
/*/
Static Function fHtmlClose() as character

    Local cHtml := "" as character

    cHtml += "<div class='foot'>Gerado em " + DtoC(Date()) + " " + Time()
    cHtml += " &nbsp;&middot;&nbsp; FXFIN001 &nbsp;&middot;&nbsp; "
    cHtml += "movimentos banc&aacute;rios (SE5) com os mesmos crit&eacute;rios do extrato FINR470, por data de disponibilidade</div>"

    cHtml += "</div>"
    cHtml += "</body></html>"

Return cHtml

/*/{Protheus.doc} fHtmlErro
Página exibida no lugar do painel quando a apuração falha.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cErro, character, Descrição do erro
@return character, Documento HTML completo
/*/
Static Function fHtmlErro(cErro as character) as character

    Local cHtml := "" as character

    cHtml += fHtmlOpen()
    cHtml += "<div class='card'><div class='empty'>"
    cHtml += "<b>N&atilde;o foi poss&iacute;vel apurar a movimenta&ccedil;&atilde;o banc&aacute;ria</b>"
    cHtml += fEsc(cErro)
    cHtml += "</div></div>"
    cHtml += fHtmlClose()

Return cHtml

/*/{Protheus.doc} fCss
Folha de estilos da página, embutida no próprio documento. Sem CDN: o
TWebEngine não alcança recurso remoto.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return character, Conteúdo CSS, sem as tags <style>
/*/
Static Function fCss() as character

    Local cCss := "" as character

    //Base
    cCss += "*{box-sizing:border-box;margin:0;padding:0;}"
    cCss += "body{font-family:'Segoe UI',Tahoma,Arial,sans-serif;background:#eef1f6;color:#1f2937;padding:18px;font-size:12px;}"
    cCss += ".wrap{max-width:1800px;margin:0 auto;}"

    //Cabeçalho e barra de ações
    cCss += ".head{display:flex;align-items:flex-start;justify-content:space-between;gap:16px;margin-bottom:14px;}"
    cCss += ".head .t{font-size:20px;font-weight:600;}"
    cCss += ".s{font-size:12px;color:#6b7280;margin-top:4px;}"
    cCss += ".note{margin:-4px 0 14px;font-size:11px;}"
    cCss += ".tools{display:flex;gap:8px;flex-shrink:0;}"
    cCss += ".tools button{background:#0c9abe;color:#fff;border:none;border-radius:6px;padding:8px 14px;"
    cCss += "font-size:12px;font-weight:600;cursor:pointer;box-shadow:0 2px 6px rgba(12,154,190,.3);}"
    cCss += ".tools button:hover{background:#0c86a5;}"

    //Cores de valor
    cCss += ".pos{color:#1a7f4b;}.neg{color:#b02a37;}.warn{color:#b26a00;}.b{font-weight:700;}"
    cCss += ".sub{color:#6b7280;font-weight:400;}"

    //Indicadores
    cCss += ".kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px;margin-bottom:14px;}"
    cCss += ".kpi{background:#fff;border-radius:10px;box-shadow:0 2px 10px rgba(16,24,40,.08);padding:12px 16px;}"
    cCss += ".k-lbl{display:block;font-size:10.5px;font-weight:600;letter-spacing:.05em;text-transform:uppercase;color:#8a94a3;}"
    cCss += ".k-val{display:block;font-size:21px;font-weight:700;margin-top:5px;font-variant-numeric:tabular-nums;}"
    cCss += ".k-sub{display:block;font-size:11px;color:#6b7280;margin-top:4px;}"

    //Cartões e seções
    cCss += ".grid2{display:grid;grid-template-columns:repeat(auto-fit,minmax(520px,1fr));gap:14px;margin-bottom:14px;}"
    cCss += ".grid2>.card{margin-bottom:0;}"
    cCss += ".card{display:block;background:#fff;border-radius:12px;box-shadow:0 2px 10px rgba(16,24,40,.08);overflow:hidden;margin-bottom:14px;}"
    cCss += ".ct{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:11px 16px;"
    cCss += "font-size:13.5px;font-weight:600;color:#0f2b45;background:#f4f7fb;border-bottom:1px solid #e5e7eb;}"
    cCss += ".ctv{font-size:12.5px;font-weight:700;font-variant-numeric:tabular-nums;}"
    cCss += "details.sec>summary{cursor:pointer;list-style:none;}"
    cCss += "details.sec>summary::-webkit-details-marker{display:none;}"
    cCss += "details.sec>summary::before{content:'\25B8';color:#9aa5b5;font-size:11px;margin-right:6px;}"
    cCss += "details.sec[open]>summary::before{content:'\25BE';}"
    cCss += "details.sec>summary{justify-content:flex-start;}"
    cCss += "details.sec>summary .ctv{margin-left:auto;}"
    cCss += ".scroll{max-height:440px;overflow:auto;}"
    cCss += ".scrollx{overflow:auto;max-height:640px;}"
    cCss += ".alertbox .ct{background:#fdf2f3;}"

    //Tabelas
    cCss += ".tb{width:100%;border-collapse:collapse;}"
    cCss += ".tb th{position:sticky;top:0;background:#fff;font-size:10px;font-weight:700;letter-spacing:.05em;text-transform:uppercase;"
    cCss += "color:#8a94a3;text-align:left;padding:8px 10px;border-bottom:2px solid #e5e7eb;white-space:nowrap;}"
    cCss += ".tb td{padding:6px 10px;border-bottom:1px solid #f1f5f9;vertical-align:top;}"
    cCss += ".tb tbody tr:hover{background:#f6f9fc;}"
    cCss += ".tb .r{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap;}"
    cCss += ".tb .c{text-align:center;}"
    cCss += ".tb .nw{white-space:nowrap;}"
    cCss += ".det td{font-size:11px;}"
    cCss += ".bcol{width:28%;}.bcol2{width:24%;}"

    //Barras
    cCss += ".bar{height:8px;background:#f1f4f8;border-radius:4px;overflow:hidden;margin:4px 0;}"
    cCss += ".bar i{display:block;height:100%;border-radius:4px;}"
    cCss += ".bar.pos i{background:#2f9e66;}.bar.neg i{background:#d0505d;}.bar.warn i{background:#e2a03f;}"

    //Avisos
    cCss += ".hint{font-size:11px;color:#6b7280;padding:9px 16px;border-top:1px solid #f1f5f9;}"
    cCss += ".hint.alert{color:#b02a37;background:#fdf2f3;}"

    //Estado vazio
    cCss += ".empty{border:1px dashed #cfd6e0;border-radius:10px;margin:14px 16px;padding:20px;text-align:center;"
    cCss += "font-size:12px;color:#8a94a3;background:#fbfcfe;}"
    cCss += ".empty b{display:block;color:#6b7280;margin-bottom:5px;font-size:13px;}"

    //Link do indicador e janela de detalhe
    cCss += ".kdet>summary{display:block;cursor:pointer;list-style:none;outline:none;}"
    cCss += ".kdet>summary::-webkit-details-marker{display:none;}"
    cCss += ".k-lnk{display:block;margin-top:6px;font-size:11px;font-weight:600;color:#0c9abe;}"
    cCss += ".kdet>summary:hover .k-lnk{text-decoration:underline;}"
    cCss += ".modal{position:fixed;top:0;left:0;right:0;bottom:0;z-index:50;background:rgba(15,23,42,.45);padding:30px 16px;cursor:default;}"
    cCss += ".mbox{max-width:980px;margin:0 auto;background:#fff;border-radius:12px;box-shadow:0 12px 40px rgba(16,24,40,.25);overflow:hidden;}"
    cCss += ".mbox>.ct{padding-right:48px;}"
    cCss += ".kdet .mx{display:none;}"
    cCss += ".kdet[open] .mx{display:block;position:fixed;z-index:60;top:36px;right:30px;right:max(30px,calc(50% - 474px));"
    cCss += "font-size:22px;line-height:1;color:#6b7280;padding:0 4px;}"
    cCss += ".kdet[open] .mx:hover{color:#1f2937;}"
    cCss += ".mbody{max-height:calc(100vh - 140px);overflow:auto;}"
    cCss += ".mbody tfoot td{padding:8px 10px;border-top:2px solid #e5e7eb;font-variant-numeric:tabular-nums;}"
    cCss += ".mdet{margin:0;border-radius:0;box-shadow:none;border-top:1px solid #e5e7eb;}"
    cCss += ".tag{display:inline-block;margin-left:6px;padding:1px 7px;border-radius:9px;background:#e6f5fa;color:#0c86a5;font-size:10px;font-weight:600;}"

    //Rodapé
    cCss += ".foot{text-align:center;font-size:11px;color:#98a2b3;margin-top:12px;}"

    //Impressão: seções abertas, sem rolagem interna e com cores mantidas
    cCss += "@media print{"
    cCss += "body{background:#fff;padding:0;}"
    cCss += ".tools,.k-lnk,.modal,.mx{display:none!important;}"
    cCss += ".card,.kpi{box-shadow:none;border:1px solid #e5e7eb;}"
    cCss += "details.sec>.body{display:block!important;}"
    cCss += ".scroll,.scrollx{max-height:none;overflow:visible;}"
    cCss += ".ct,.bar i,.kpi{-webkit-print-color-adjust:exact;print-color-adjust:exact;}"
    cCss += ".tb tr{break-inside:avoid;page-break-inside:avoid;}"
    cCss += "}"
    cCss += "@page{size:A4 landscape;margin:10mm 8mm;}"

Return cCss

/*/{Protheus.doc} fExcel
Exporta para Excel a apuração que está na tela.

Usa os movimentos já apurados (aMovAtu), e não uma nova consulta: o que vai
para a planilha é exatamente o que a pessoa está vendo.

Duas abas:
- Movimentos: as colunas da planilha que o financeiro montava a partir do
  FINR470, mais vencimento, valor original, juros/multa, desconto, dias de
  atraso e categoria de custo financeiro
- Por Natureza: total de entradas e saídas por natureza, no lugar da tabela
  dinâmica que era feita à mão

Mesma técnica de FXCPR001: FWMSExcel em .xls (SpreadsheetML), gravado no
AppServer e copiado para a estação com CpyS2T antes do ShellExecute.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@return nil
/*/
Static Function fExcel()

    Local aM       := {} as array
    Local aNat     := {} as array
    Local aCta     := {} as array
    Local cAba1    := "Movimentos" as character
    Local cAba2    := "Por Natureza" as character
    Local cTab1    := "" as character
    Local cTab2    := "" as character
    Local cNomeArq := "" as character
    Local cArqSrv  := "" as character
    Local cArqCli  := "" as character
    Local cDirCli  := "" as character
    Local cDias    := "" as character
    Local cCusto   := "" as character
    Local nEnt     := 0 as numeric
    Local nSai     := 0 as numeric
    Local nTotEnt  := 0 as numeric
    Local nTotSai  := 0 as numeric
    Local nI       := 0 as numeric
    Local nPos     := 0 as numeric
    Local lOk      := .F. as logical
    Local oExcel   as object

    If Empty(aMovAtu)
        MsgStop("Não há nada apurado para exportar." + CRLF + CRLF + ;
                "Escolha os filtros, clique em Aplicar filtros e tente novamente.",;
                "Painel de Movimentação Bancária")
        Return
    EndIf

    cNomeArq := "FXFIN001_" + DToS(dCboDtDe) + "_" + DToS(dCboDtAte) + "_" + ;
                StrTran(StrTran(Time(), ":", ""), " ", "") + ".xls"
    cArqSrv  := "\system\" + cNomeArq
    cTab1    := "Movimentação Bancária - " + AllTrim(cCboFil) + " - " + cTxtCta + fTxtFiltro(" - ", .F.) + " - " + ;
                fFmtData(DToS(dCboDtDe)) + " a " + fFmtData(DToS(dCboDtAte))
    cTab2    := "Entradas e Saídas por Natureza" + fTxtFiltro(" - ", .F.) + " - " + fFmtData(DToS(dCboDtDe)) + " a " + fFmtData(DToS(dCboDtAte))

    oExcel := FWMSExcel():New()

    //Aba 1 - movimentos. Código de formatação: 1-Geral, 2-Numérico, 3-Monetário
    oExcel:AddworkSheet(cAba1)
    oExcel:AddTable(cAba1, cTab1)

    oExcel:AddColumn(cAba1, cTab1, "Banco"              , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Agência"            , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Conta"              , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Data"               , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Operação"           , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Documento"          , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Prefixo/Título"     , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Entradas"           , 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Saídas"             , 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Natureza"           , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Descrição Natureza" , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Beneficiário"       , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Cliente/Fornecedor" , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Centro de Custo"    , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Vencimento"         , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Vencimento Real"    , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Valor Original"     , 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Juros/Multa"        , 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Desconto"           , 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Dias de Atraso"     , 3, 1)
    oExcel:AddColumn(cAba1, cTab1, "Custo Financeiro"   , 1, 1)
    oExcel:AddColumn(cAba1, cTab1, "Valor Custo Financ.", 3, 3)
    oExcel:AddColumn(cAba1, cTab1, "Conciliado"         , 1, 1)

    For nI := 1 To Len(aMovAtu)

        aM   := aMovAtu[nI]
        aCta := StrTokArr2(aM[M_CONTA], "/", .T.)
        nEnt := 0
        nSai := 0

        If aM[M_RECPAG] == "P"
            nSai := aM[M_VALOR]
        Else
            nEnt := aM[M_VALOR]
        EndIf

        nTotEnt += nEnt
        nTotSai += nSai

        cDias := ""

        If aM[M_TEMVENC]
            cDias := cValToChar(aM[M_DIAS])
        EndIf

        cCusto := fSemEntidade(aM[M_CATCUSTO])

        aAdd(aCta, "")
        aAdd(aCta, "")
        aAdd(aCta, "")

        oExcel:AddRow(cAba1, cTab1, {aCta[1], aCta[2], aCta[3], fFmtData(aM[M_DATA]), aM[M_HIST], aM[M_DOC],;
                                     aM[M_TITULO], nEnt, nSai, aM[M_NATUREZ], aM[M_DESCNAT], aM[M_BENEF],;
                                     aM[M_CLIFOR], aM[M_CC], fFmtData(aM[M_VENCORI]), fFmtData(aM[M_VENCTO]), aM[M_VLORIG],;
                                     aM[M_JUROS], aM[M_DESCONTO], cDias, cCusto, aM[M_VLCUSTO],;
                                     fSimNao(aM[M_CONC])})

        //Agrupamento por natureza para a segunda aba
        nPos := aScan(aNat, {|x| x[1] == aM[M_NATUREZ]})

        If nPos == 0
            aAdd(aNat, {aM[M_NATUREZ], aM[M_DESCNAT], 0, 0})
            nPos := Len(aNat)
        EndIf

        aNat[nPos][3] += nEnt
        aNat[nPos][4] += nSai

    Next

    oExcel:AddRow(cAba1, cTab1, {"TOTAL GERAL", "", "", "", "", "", "", nTotEnt, nTotSai, "", "", "", "", "",;
                                 "", "", 0, 0, 0, "", "", 0, ""})

    //Aba 2 - por natureza, em ordem de descrição como na planilha original
    aSort(aNat, , , {|x, y| x[2] < y[2]})

    oExcel:AddworkSheet(cAba2)
    oExcel:AddTable(cAba2, cTab2)

    oExcel:AddColumn(cAba2, cTab2, "Natureza"          , 1, 1)
    oExcel:AddColumn(cAba2, cTab2, "Descrição"         , 1, 1)
    oExcel:AddColumn(cAba2, cTab2, "Total de Entradas" , 3, 3)
    oExcel:AddColumn(cAba2, cTab2, "Total de Saídas"   , 3, 3)

    For nI := 1 To Len(aNat)
        oExcel:AddRow(cAba2, cTab2, {aNat[nI][1], aNat[nI][2], aNat[nI][3], aNat[nI][4]})
    Next

    oExcel:AddRow(cAba2, cTab2, {"TOTAL GERAL", "", nTotEnt, nTotSai})

    MsgRun("Gerando a planilha...", "Painel de Movimentação Bancária",;
           {|| oExcel:Activate(), oExcel:GetXMLFile(cArqSrv)})

    If !File(cArqSrv)
        MsgStop("Não foi possível gravar a planilha no servidor (" + cArqSrv + ").",;
                "Painel de Movimentação Bancária")
        Return
    EndIf

    //GetTempPath resolve na estação do SmartClient; o arquivo acima foi
    //gravado no AppServer. CpyS2T faz a ponte entre as duas máquinas
    cDirCli := AllTrim(GetTempPath())

    If !Empty(cDirCli) .And. !(Right(cDirCli, 1) == "\")
        cDirCli += "\"
    EndIf

    lOk := CpyS2T(cArqSrv, cDirCli, .T.)

    If lOk
        cArqCli := cDirCli + cNomeArq
        ShellExecute("open", cArqCli, "", cDirCli, 1)
    Else
        MsgStop("A planilha foi gerada no servidor, em " + cArqSrv + ", mas não " + ;
                "pôde ser copiada para a estação." + CRLF + CRLF + ;
                "Verifique a permissão de escrita em " + cDirCli + ".",;
                "Painel de Movimentação Bancária")
    EndIf

    FErase(cArqSrv)

Return

/*/{Protheus.doc} fSemEntidade
Troca as entidades HTML usadas nas categorias de custo pelos caracteres
correspondentes, para a planilha.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cTexto, character, Texto com entidades HTML
@return character, Texto puro
/*/
Static Function fSemEntidade(cTexto as character) as character

    Local cRet := "" as character

    cRet := cTexto
    cRet := StrTran(cRet, "&ccedil;", "ç")
    cRet := StrTran(cRet, "&atilde;", "ã")
    cRet := StrTran(cRet, "&aacute;", "á")
    cRet := StrTran(cRet, "&iacute;", "í")

Return cRet

/*/{Protheus.doc} fSimNao
Converte um lógico em "Sim" ou vazio.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param lVal, logical, Valor
@return character, "Sim" ou vazio
/*/
Static Function fSimNao(lVal as logical) as character

    Local cRet := "" as character

    If lVal
        cRet := "Sim"
    EndIf

Return cRet

/*/{Protheus.doc} fFmtData
Converte uma data de AAAAMMDD para DD/MM/AAAA.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cData, character, Data em AAAAMMDD
@return character, Data em DD/MM/AAAA, ou vazio quando fora do formato
/*/
Static Function fFmtData(cData as character) as character

    Local cRet := "" as character
    Local cAux := "" as character

    cAux := AllTrim(cValToChar(cData))

    If Len(cAux) == 8
        cRet := SubStr(cAux, 7, 2) + "/" + SubStr(cAux, 5, 2) + "/" + SubStr(cAux, 1, 4)
    EndIf

Return cRet

/*/{Protheus.doc} fFmtVlr
Formata um valor monetário.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric, Valor a formatar
@return character, Valor formatado
/*/
Static Function fFmtVlr(nVal as numeric) as character
Return AllTrim(Transform(nVal, "@E 999,999,999.99"))

/*/{Protheus.doc} fVlrOuVazio
Valor formatado, ou vazio quando zero. Usado nas colunas opcionais do
detalhamento, para que a ausência do dado não se confunda com valor zero.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric, Valor a formatar
@return character, Valor formatado ou vazio
/*/
Static Function fVlrOuVazio(nVal as numeric) as character

    Local cRet := "" as character

    If nVal <> 0
        cRet := fFmtVlr(nVal)
    EndIf

Return cRet

/*/{Protheus.doc} fFmtPct
Formata um percentual com uma casa decimal.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric, Percentual (0 a 100)
@return character, Percentual formatado com o símbolo
/*/
Static Function fFmtPct(nVal as numeric) as character
Return AllTrim(Transform(nVal, "@E 9,999.9")) + "%"

/*/{Protheus.doc} fPct
Percentual de uma parte sobre o total, protegido contra divisão por zero.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nParte, numeric, Parte
@param nTotal, numeric, Total
@return numeric, Percentual (0 a 100)
/*/
Static Function fPct(nParte as numeric, nTotal as numeric) as numeric

    Local nRet := 0 as numeric

    If nTotal <> 0
        nRet := nParte / nTotal * 100
    EndIf

Return nRet

/*/{Protheus.doc} fClsVlr
Classe CSS adicional do valor. Valor negativo recebe destaque em vermelho.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric, Valor a avaliar
@return character, " neg" para valor negativo, vazio nos demais casos
/*/
Static Function fClsVlr(nVal as numeric) as character

    Local cRet := "" as character

    If nVal < 0
        cRet := " neg"
    EndIf

Return cRet

/*/{Protheus.doc} fClsJur
Classe CSS de valores de juros: destaque quando houver juros.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param nVal, numeric, Valor de juros
@return character, " neg b" quando positivo, vazio nos demais casos
/*/
Static Function fClsJur(nVal as numeric) as character

    Local cRet := "" as character

    If nVal > 0
        cRet := " neg b"
    EndIf

Return cRet

/*/{Protheus.doc} fClsAlerta
Classe CSS de alerta condicional.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param lAlerta, logical, .T. aplica o destaque
@return character, " neg b" ou vazio
/*/
Static Function fClsAlerta(lAlerta as logical) as character

    Local cRet := "" as character

    If lAlerta
        cRet := " neg b"
    EndIf

Return cRet

/*/{Protheus.doc} fNum
Converte para numérico o valor devolvido pela consulta. O driver pode
entregar o valor como texto, dependendo do tipo da expressão.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param xVal, variant, Valor lido da consulta
@return numeric, Valor numérico
/*/
Static Function fNum(xVal as variant) as numeric

    Local nRet := 0 as numeric

    If ValType(xVal) == "N"
        nRet := xVal
    ElseIf ValType(xVal) == "C"
        nRet := Val(AllTrim(xVal))
    EndIf

Return nRet

/*/{Protheus.doc} fEsc
Neutraliza os caracteres reservados do HTML vindos do banco de dados.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cTexto, character, Texto original
@return character, Texto seguro para interpolar no HTML
/*/
Static Function fEsc(cTexto as character) as character

    Local cRet := "" as character

    cRet := AllTrim(cValToChar(cTexto))
    cRet := StrTran(cRet, "&", "&amp;")
    cRet := StrTran(cRet, "<", "&lt;")
    cRet := StrTran(cRet, ">", "&gt;")
    cRet := StrTran(cRet, Chr(34), "&quot;")
    cRet := StrTran(cRet, Chr(39), "&#39;")
    cRet := StrTran(cRet, Chr(13), " ")
    cRet := StrTran(cRet, Chr(10), " ")

Return cRet

/*/{Protheus.doc} fEscVazio
Texto escapado, ou um marcador em cinza quando vazio.

@type  Static Function
@author Lucas - BMTEC
@since 09/10/2026
@param cTexto, character, Texto original
@param cVazio, character, Marcador exibido quando vazio (já em HTML)
@return character, HTML do texto
/*/
Static Function fEscVazio(cTexto as character, cVazio as character) as character

    Local cRet := "" as character

    If Empty(cTexto)
        cRet := "<span class='sub'>" + cVazio + "</span>"
    Else
        cRet := fEsc(cTexto)
    EndIf

Return cRet
