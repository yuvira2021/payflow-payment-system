package com.payflow.core.payment.service;
import java.util.UUID; import com.payflow.core.payment.dto.PaymentResult; import org.springframework.stereotype.Service; @Service public class ReversalService {private final PaymentService payments;public ReversalService(PaymentService p){payments=p;}public PaymentResult reverse(UUID actor,String key,UUID id){return payments.reverse(actor,key,id);}}
