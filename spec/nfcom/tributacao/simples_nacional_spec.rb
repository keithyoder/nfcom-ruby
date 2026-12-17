# frozen_string_literal: true

require 'spec_helper'

# IBS/CBS no Simples Nacional (NT 2026.005)
RSpec.describe Nfcom::Tributacao::SimplesNacional do
  include_context 'com certificado mockado'

  let(:configuration) { Nfcom.configuration }
  let(:antes) { Time.new(2026, 12, 31, 23, 59, 59, '-03:00') }
  let(:depois) { Time.new(2027, 1, 1, 0, 0, 0, '-03:00') }
  let(:data_emissao) { depois }
  let(:regime) { :simples_nacional }
  let(:tributos) { { cst_ibscbs: '000', c_class_trib: '000001', p_ibs_sn: '0.01', p_cbs_sn: '1.2345' } }
  let(:endereco) do
    { logradouro: 'Rua A', numero: '1', bairro: 'Centro', municipio: 'Recife',
      codigo_municipio: '2611606', uf: 'PE', cep: '50000000' }
  end

  # Alíquotas fictícias, apenas para os testes
  let(:nota) do
    Nfcom::Models::Nota.new(serie: 1, numero: 1, data_emissao: data_emissao).tap do |n|
      n.emitente = Nfcom::Models::Emitente.new(cnpj: '11222333000181', razao_social: 'Provedor',
                                               inscricao_estadual: '123456789', regime_tributario: regime,
                                               endereco: endereco)
      n.destinatario = Nfcom::Models::Destinatario.new(cpf: '52998224725', razao_social: 'Cliente',
                                                       tipo_assinante: :residencial, endereco: endereco)
      n.assinante = Nfcom::Models::Assinante.new(codigo: 'A1', tipo: 3, tipo_servico: 4,
                                                 numero_contrato: '1', data_inicio_contrato: Date.new(2026, 1, 1))
      n.fatura = Nfcom::Models::Fatura.new(competencia: '202701', data_vencimento: '2027-02-10',
                                           codigo_barras: '1' * 44, valor_fatura: 199.8)
      2.times do
        n.add_item({ codigo_servico: '0303', descricao: 'Internet', classe_consumo: :assinatura_multimidia,
                     cfop: '5307', quantidade: 1, valor_unitario: 99.9 }.merge(tributos))
      end
      n.gerar_chave_acesso
    end
  end

  let(:xml) do
    gerado = Nfcom::Builder::XmlBuilder.new(nota, configuration).gerar
    Nfcom::Builder::Signature.new(configuration).assinar(gerado)
  end
  let(:doc) { Nokogiri::XML(xml).tap(&:remove_namespaces!) }

  def erros_de_schema(xml)
    Dir.chdir(File.expand_path('../../fixtures/schemas/nfcom_nt2026_005', __dir__)) do
      Nokogiri::XML::Schema(File.open('nfcom_v1.00.xsd')).validate(Nokogiri::XML(xml)).map(&:message)
    end
  end

  def texto(caminho)
    doc.at_xpath(caminho)&.text
  end

  shared_examples 'leiaute anterior' do
    it 'mantém ICMS00, sem IBS/CBS' do
      expect(doc.xpath('//det/imposto/ICMS00').size).to eq(2)
      expect(doc.xpath('//ICMSSN | //IBSCBS | //IBSCBSTot | //vTotDFe')).to be_empty
    end

    it 'é válido no schema oficial' do
      expect(erros_de_schema(xml)).to be_empty
    end
  end

  context 'com CRT 1 a partir de 2027' do
    it 'é válido no schema oficial' do
      expect(erros_de_schema(xml)).to be_empty
    end

    it 'emite ICMSSN no lugar de ICMS00' do
      expect(texto('//det/imposto/ICMSSN/CST')).to eq('90')
      expect(texto('//det/imposto/ICMSSN/indSN')).to eq('1')
      expect(doc.xpath('//ICMS00')).to be_empty
    end

    it 'emite gTribSN sem gIBSCBS nem tpRegimeIBSCBS' do
      expect(texto('//det/imposto/IBSCBS/gTribSN/gIBSSN/pIBSSN')).to eq('0.0100')
      expect(texto('//det/imposto/IBSCBS/gTribSN/gIBSSN/vIBSSN')).to eq('0.01')
      expect(texto('//det/imposto/IBSCBS/gTribSN/gCBSSN/vCBSSN')).to eq('1.23')
      expect(doc.xpath('//gIBSCBS | //tpRegimeIBSCBS')).to be_empty
    end

    it 'soma nos totais os valores arredondados dos itens' do
      expect(texto('//total/IBSCBSTot/gTribSN/vIBSSN')).to eq('0.02')
      expect(texto('//total/IBSCBSTot/gTribSN/vCBSSN')).to eq('2.46')
      expect(texto('//total/vTotDFe')).to eq(texto('//total/vNF'))
    end

    it 'gera o DANFE-COM' do
      expect(Nfcom::Builder::DanfeCom.new(xml).gerar).to start_with('%PDF')
    end

    context 'sem os dados de IBS/CBS' do
      let(:tributos) { {} }

      it 'aponta os campos ausentes em cada item' do
        expect(nota.erros).to include('Item 1: cClassTrib deve ter 6 dígitos',
                                      'Item 2: Alíquota efetiva da CBS no Simples é obrigatória')
      end

      it 'não gera XML com valores zerados' do
        expect { xml }.to raise_error(Nfcom::Errors::ValidationError)
      end
    end
  end

  context 'com CRT 1 antes de 2027' do
    let(:data_emissao) { antes }
    let(:tributos) { {} }

    it_behaves_like 'leiaute anterior'

    it 'não exige os dados de IBS/CBS' do
      expect(nota.erros).to be_empty
    end
  end

  %i[simples_excesso normal].each do |outro_regime|
    context "com regime #{outro_regime} em 2027" do
      let(:regime) { outro_regime }

      it_behaves_like 'leiaute anterior'
    end
  end

  context 'com data de início antecipada' do
    let(:data_emissao) { antes }

    before { configuration.data_inicio_ibscbs_homologacao = Date.new(2026, 12, 1) }

    it 'vale em homologação' do
      expect(doc.xpath('//ICMSSN')).not_to be_empty
    end

    it 'é ignorada em produção' do
      configuration.ambiente = :producao

      expect(doc.xpath('//ICMSSN')).to be_empty
    end
  end

  context 'com tpRegimeIBSCBS informado' do
    it 'rejeita a nota como não suportada' do
      nota.emitente.tp_regime_ibscbs = 1

      expect(nota.erros.join).to include('não é suportado')
    end
  end
end
