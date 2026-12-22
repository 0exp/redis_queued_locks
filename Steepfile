# frozen_string_literal: true

target :lib do
  signature 'sig'

  check 'lib'
  ignore 'spec'

  library 'timeout'
  library 'securerandom'
  library 'logger'
  library 'monitor'
  library 'digest'

  configure_code_diagnostics(Steep::Diagnostic::Ruby.strict)
end
