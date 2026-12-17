# frozen_string_literal: true

require 'date'

module Nfcom
  module Tributacao
    # IBS e CBS de optantes do Simples Nacional sem regime regular (NT 2026.005).
    #
    # As regras valem para CRT 1 a partir de 01/01/2027 (Resolução CGSN nº 196/2026),
    # sempre conforme a data de emissão da nota.
    module SimplesNacional
      INICIO = Date.new(2027, 1, 1)
      CRT = 1

      module_function

      # @return [Boolean] se a nota deve ser gerada com ICMSSN e gTribSN
      def aplicavel?(nota, configuration)
        nota.emitente&.regime_tributario_codigo == CRT &&
          !nota.data_emissao.nil? &&
          nota.data_emissao.to_date >= configuration.data_inicio_ibscbs
      end

      # @return [Array<String>] campos de IBS/CBS ausentes ou inválidos no item
      def erros_item(item)
        errors = []
        errors << 'CST do IBS/CBS deve ter 3 dígitos' unless item.cst_ibscbs.to_s.match?(/\A\d{3}\z/)
        errors << 'cClassTrib deve ter 6 dígitos' unless item.c_class_trib.to_s.match?(/\A\d{6}\z/)
        errors << 'Alíquota efetiva do IBS no Simples é obrigatória' unless aliquota_valida?(item.p_ibs_sn)
        errors << 'Alíquota efetiva da CBS no Simples é obrigatória' unless aliquota_valida?(item.p_cbs_sn)
        errors
      end

      def aliquota_valida?(aliquota)
        numero = Float(aliquota.to_s, exception: false)
        !numero.nil? && numero >= 0 && numero < 1000
      end

      # Valor do tributo, arredondado em 2 casas sem erro de ponto flutuante
      def calcular_valor(base, aliquota)
        (Rational(base.to_f.round(2).to_s) * Rational(aliquota.to_s) / 100).round(2)
      end
    end
  end
end
