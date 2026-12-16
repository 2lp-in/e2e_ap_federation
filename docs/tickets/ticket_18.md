
  # #18 feat(federation): implement Misskey compatibility layer (rich         
  reactions and quote renotes) (closed)                                       
                                                                              
  @lumenpink created 2026-09-21 22:09                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Support Misskey-specific extensions in the ActivityPub federation layer.    
  Misskey heavily relies on quote posts (Renotes with commentary) and custom  
  emoji reactions.                                                            
                                                                              
  ### Requirements                                                            
                                                                              
  1. Parse and ingest incoming Misskey _misskey_quote / quoteUrl objects into 
  ExtendedEntry and Microsub notifications.                                   
  2. Handle incoming Misskey custom emoji reactions (Like activity with custom
  unicode or custom emoji URI tag) and map to InteractionRepository.          
  3. Support outgoing quote renotes when reposting with commentary.           
  4. Unit and functional test coverage in tests/Unit/ActivityPub/ and         
  tests/Functional/.                                                          

